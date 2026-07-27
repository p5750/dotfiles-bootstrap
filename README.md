# dotfiles-bootstrap

Minimal public bootstrap for the private `p5750/dotfiles` repo on a fresh macOS machine.

## Usage

```sh
curl -fsSL https://raw.githubusercontent.com/p5750/dotfiles-bootstrap/main/install.sh | bash
```

The script re-attaches `/dev/tty`, so the GitHub login and the profile prompt work
even through the pipe.

## What it does

1. Asks for `DOTFILES_PROFILE` (`personal` / `work`) — resolved first, because the
   dotfiles' `scripts/setup-mac.bash` hard-fails without it.
2. Installs **Nix** (official NixOS installer, pinned by SHA-256, flakes enabled).
3. Realises **git** and **gh** from a pinned nixpkgs revision and prepends them to
   `PATH` **for this process only** — nothing is installed into any profile.
4. `gh auth login` (skipped if already authenticated).
5. Clones (or fast-forwards) `p5750/dotfiles` into `INSTALL_DIR` over https, using an
   ephemeral `gh auth git-credential` helper.
6. Writes `config/dotfiles-profile.local` if missing (it is gitignored, so a fresh
   clone never has it).
7. `exec`s `scripts/setup.bash` in the checkout.

This script stays deliberately ignorant of the private repo's layout — it clones,
supplies a profile, and hands over. Validating that the checkout actually describes
this machine is the dotfiles' own job, and it aborts with instructions if not.

Homebrew is **not** installed here — the dotfiles' `scripts/setup-homebrew.bash` does
that with a commit-pinned installer, and Homebrew is cask-only in that repo. Likewise
git and gh are permanently provided by Nix (`nix/home/packages/common.nix`), so this
script never leaves a second copy on `PATH`.

## Environment variables

| Variable | Default | Purpose |
|---|---|---|
| `DOTFILES_PROFILE` | prompt | `personal` or `work`; skips the prompt |
| `INSTALL_DIR` | `$HOME/repos/github.com/p5750/dotfiles` | checkout location |
| `DOTFILES_REPO` | `p5750/dotfiles` | repo to clone |
| `NIXPKGS_REV` | pinned in the script | nixpkgs rev used for the throwaway git/gh |
| `DOTFILES_BOOTSTRAP_NO_SETUP` | unset | stop before `scripts/setup.bash` (dry run) |

## Prerequisites

The dotfiles repo must already contain a committed host entry describing this
machine. The setup scripts check this and abort with instructions if it is missing
or does not match.

## Maintenance

- `NIX_INSTALLER_SHA256` is duplicated in the dotfiles repo at
  `scripts/setup-nix.bash`. Upstream changes the unversioned installer URL from time
  to time; both copies fail closed and both need updating. See the dotfiles'
  `docs/supply-chain.md`.
- `NIXPKGS_REV` only supplies the throwaway git/gh. Keeping it in sync with the
  `nixpkgs` rev in the dotfiles `flake.lock` turns step 3 into a store cache hit;
  letting it drift is harmless, just a slower first run.
