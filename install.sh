#!/bin/sh
set -eu

DOTFILES_REPO="p5750/dotfiles"
INSTALL_DIR="${INSTALL_DIR:-$HOME/repos/github.com/p5750/dotfiles}"

echo "=== dotfiles bootstrap ==="

# 1. Homebrew
if ! command -v brew >/dev/null 2>&1; then
    echo "Installing Homebrew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    eval "$(/opt/homebrew/bin/brew shellenv)"
fi

# 2. git + gh
echo "Installing git and gh..."
brew install git gh

# 3. GitHub 認証
if ! gh auth status >/dev/null 2>&1; then
    echo "Authenticating with GitHub..."
    gh auth login --web --git-protocol https
fi

# 4. Clone or update
if [ -d "$INSTALL_DIR" ]; then
    echo "Updating dotfiles..."
    git -C "$INSTALL_DIR" pull
else
    echo "Cloning dotfiles..."
    mkdir -p "$(dirname "$INSTALL_DIR")"
    gh repo clone "$DOTFILES_REPO" "$INSTALL_DIR"
fi

# 5. セットアップ実行
/bin/bash "$INSTALL_DIR/scripts/setup.bash"
