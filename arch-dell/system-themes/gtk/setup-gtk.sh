#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/lib.sh"

command -v git >/dev/null || die "git missing; install it first"

share_dir="$HOME/.local/share/mac-tahoe"
theme_dir="$share_dir/MacTahoe-gtk-theme"
repo="https://github.com/vinceliuice/MacTahoe-gtk-theme.git"

ensure_clone() {
  if [ -d "$theme_dir/.git" ]; then
    git -C "$theme_dir" pull --ff-only || echo "note: could not update MacTahoe, using local copy"
    return 0
  fi
  if [ -x "$theme_dir/install.sh" ]; then
    return 0
  fi
  ensure_dir "$share_dir"
  if [ -e "$theme_dir" ] || [ -L "$theme_dir" ]; then
    backup_path "$theme_dir"
  fi
  git clone "$repo" "$theme_dir"
}

ensure_clone
install -Dm755 "$_dotfiles_root/system-themes/gtk/mac-tahoe/reload.sh" "$share_dir/reload.sh"
bash "$share_dir/reload.sh"
echo "done: MacTahoe gtk theme"
