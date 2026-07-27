#!/usr/bin/env bash
# Bootstrap a fresh macOS machine for the private p5750/dotfiles repo.
#
# Design notes (see p5750/dotfiles docs/nix.md, docs/supply-chain.md):
#   - CLI tools are owned by Nix, Homebrew is cask-only. This script therefore
#     never `brew install`s anything; it installs Nix first and borrows git/gh
#     from a pinned nixpkgs for the duration of the clone only.
#   - Homebrew itself is installed later by the dotfiles' own setup scripts, with a
#     commit-pinned installer, so it is deliberately absent here.
#   - Keep this script ignorant of the private repo's layout: it clones, supplies a
#     profile, and hands over. Validation of the checkout lives on the other side.
#   - `darwin-rebuild switch` does NOT need an external git: Nix >= 2.19 resolves
#     `git+file:` via libgit2. git is needed only to clone.
set -euo pipefail

DOTFILES_REPO="${DOTFILES_REPO:-p5750/dotfiles}"
INSTALL_DIR="${INSTALL_DIR:-$HOME/repos/github.com/p5750/dotfiles}"

# Pinned Nix installer. The URL is unversioned, so it is fixed by checksum and
# fails closed when upstream changes it. The same hash lives in the dotfiles repo
# at scripts/setup-nix.bash — update both. See dotfiles docs/supply-chain.md.
NIX_INSTALLER_URL="https://artifacts.nixos.org/nix-installer"
NIX_INSTALLER_SHA256="59363c682e11950f3b6885a88ce774d3b70c47182644e0eedd98c6dd2ba08580"

# nixpkgs revision used *only* to obtain git/gh for the clone. Keeping it equal to
# the `nixpkgs` rev in the dotfiles flake.lock makes this a store cache hit instead
# of a second nixpkgs download; drifting is harmless, just slower.
NIXPKGS_REV="${NIXPKGS_REV:-b471514bed69eff5255c8e63c1f80e5fe56c616f}"

# Set to skip the final hand-off to scripts/setup.bash (dry run of this script).
NO_SETUP="${DOTFILES_BOOTSTRAP_NO_SETUP:-}"

TMPDIR_BOOTSTRAP="$(mktemp -d)"
trap '/bin/rm -rf "${TMPDIR_BOOTSTRAP}"' EXIT

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# `curl … | bash` leaves stdin bound to the pipe, so anything interactive has
# nothing to read. Re-attach the controlling terminal, lazily: a run with
# DOTFILES_PROFILE set and gh already authenticated needs no terminal at all.
# The subshell probes /dev/tty without aborting the script — a failed redirect on
# `exec` is fatal and cannot be trapped.
attach_tty() {
  [[ -t 0 ]] && return 0
  (exec 3< /dev/tty) 2>/dev/null || return 1
  exec < /dev/tty
}

# --- 0. preconditions ---------------------------------------------------------

[[ "$(uname)" == "Darwin" ]] || die "macOS only (got $(uname))."

# --- 1. profile ---------------------------------------------------------------
# Resolved before anything expensive: scripts/setup-mac.bash hard-fails without it.

profile="${DOTFILES_PROFILE:-}"
while [[ "${profile}" != "personal" && "${profile}" != "work" ]]; do
  [[ -n "${profile}" ]] && printf 'Invalid profile: %s\n' "${profile}" >&2
  attach_tty || die "DOTFILES_PROFILE is unset and no terminal is available. Re-run with DOTFILES_PROFILE=personal or DOTFILES_PROFILE=work."
  read -r -p "DOTFILES_PROFILE [personal/work]: " profile
done
log "profile: ${profile}"

# --- 2. Nix -------------------------------------------------------------------

if ! type nix &>/dev/null; then
  log "Installing Nix"
  installer="${TMPDIR_BOOTSTRAP}/nix-installer"
  curl --proto '=https' --tlsv1.2 -sSf -L "${NIX_INSTALLER_URL}" -o "${installer}"
  if ! echo "${NIX_INSTALLER_SHA256}  ${installer}" | shasum -a 256 -c -; then
    die "nix-installer checksum mismatch; upstream may have changed. Review it, then update NIX_INSTALLER_SHA256 here and in dotfiles scripts/setup-nix.bash."
  fi
  sh "${installer}" install --no-confirm --extra-conf "experimental-features = nix-command flakes"
fi

# The installer only wires up new shells, so source the profile for this one.
if ! type nix &>/dev/null; then
  # shellcheck source=/dev/null
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi
type nix &>/dev/null || die "nix installed but not on PATH."
log "nix: $(nix --version)"

# --- 3. git / gh, from Nix, for this process only -----------------------------
# Not installed into any profile: `nix build` realises the store paths and we
# prepend them to PATH. Nothing is left behind on the machine's PATH afterwards.

log "Fetching git and gh from nixpkgs (${NIXPKGS_REV:0:12})"
nixpkgs_ref="github:NixOS/nixpkgs/${NIXPKGS_REV}"
git_out="$(nix build --no-link --print-out-paths "${nixpkgs_ref}#git.out")"
gh_out="$(nix build --no-link --print-out-paths "${nixpkgs_ref}#gh.out")"
export PATH="${git_out}/bin:${gh_out}/bin:${PATH}"

# --- 4. GitHub auth -----------------------------------------------------------

if ! gh auth status &>/dev/null; then
  log "Authenticating with GitHub"
  attach_tty || die "GitHub authentication is required but no terminal is available. Run 'gh auth login' first, then re-run this script."
  # gh offers to run `gh auth setup-git`, which writes a credential helper into
  # the global gitconfig. ~/.gitconfig is read *after* $XDG_CONFIG_HOME/git/config,
  # so a stray one would override the dotfiles' own helper block. Send any such
  # write to a throwaway file.
  GIT_CONFIG_GLOBAL="${TMPDIR_BOOTSTRAP}/gitconfig" \
    gh auth login --hostname github.com --git-protocol https --web
fi

# --- 5. clone / update --------------------------------------------------------

if [[ -e "${INSTALL_DIR}" ]]; then
  [[ -d "${INSTALL_DIR}/.git" ]] || die "${INSTALL_DIR} exists but is not a git repository."
  log "Updating ${INSTALL_DIR}"
  ( cd "${INSTALL_DIR}" && git pull --ff-only )
else
  log "Cloning ${DOTFILES_REPO} into ${INSTALL_DIR}"
  mkdir -p "$(dirname "${INSTALL_DIR}")"
  # https remote, matching the credential helper the dotfiles configure. That helper
  # points at the Nix profile's gh, which does not exist until the first switch, so
  # pass an ephemeral one here instead of relying on global git config.
  git -c credential.helper= \
      -c 'credential.helper=!gh auth git-credential' \
      clone "https://github.com/${DOTFILES_REPO}.git" "${INSTALL_DIR}"
fi

# --- 6. machine-local profile file --------------------------------------------
# gitignored, so a fresh clone never has it and the setup scripts refuse to run.

profile_local="${INSTALL_DIR}/config/dotfiles-profile.local"
if [[ -f "${profile_local}" ]]; then
  log "Keeping existing $(basename "${profile_local}")"
else
  log "Writing ${profile_local}"
  printf 'export DOTFILES_PROFILE="%s"\n' "${profile}" > "${profile_local}"
fi

# --- 7. hand off --------------------------------------------------------------
# Everything past this point — including validating that the checkout describes
# this machine — belongs to the dotfiles repo, which knows its own layout.

if [[ -n "${NO_SETUP}" ]]; then
  log "DOTFILES_BOOTSTRAP_NO_SETUP set; skipping ${INSTALL_DIR}/scripts/setup.bash"
  exit 0
fi

log "Running scripts/setup.bash"
exec /bin/bash "${INSTALL_DIR}/scripts/setup.bash"
