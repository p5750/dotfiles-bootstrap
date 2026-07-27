# dotfiles-bootstrap

Minimal public bootstrap for the private `p5750/dotfiles` repo on a fresh macOS machine.

## Usage

```sh
curl -fsSL https://raw.githubusercontent.com/p5750/dotfiles-bootstrap/main/install.sh | bash
```

The script re-attaches `/dev/tty`, so the GitHub login works even through the pipe.

## What it does

1. Installs **Nix** (official NixOS installer, pinned by SHA-256, flakes enabled).
2. Realises **git** and **gh** from a pinned nixpkgs revision and prepends them to
   `PATH` **for this process only** — nothing is installed into any profile.
3. `gh auth login` (skipped if already authenticated).
4. Clones (or fast-forwards) `p5750/dotfiles` into `INSTALL_DIR` over https, using an
   ephemeral `gh auth git-credential` helper.
5. `exec`s `scripts/setup.bash` in the checkout.

This script stays deliberately ignorant of the private repo's layout — it clones
and hands over. Validating that the checkout actually describes this machine, and
resolving `DOTFILES_PROFILE` (prompting interactively if unset), are the dotfiles'
own job — see its `scripts/common.bash` and `scripts/setup-mac.bash` — and it aborts
with instructions if either fails.

Homebrew is **not** installed here — the dotfiles' `scripts/setup-homebrew.bash` does
that with a commit-pinned installer, and Homebrew is cask-only in that repo. Likewise
git and gh are permanently provided by Nix (`nix/home/packages/common.nix`), so this
script never leaves a second copy on `PATH`.

## Environment variables

| Variable | Default | Purpose |
|---|---|---|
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
  `nixpkgs` rev in the dotfiles `flake.lock` turns step 2 into a store cache hit;
  letting it drift is harmless, just a slower first run.
