#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/lib.sh"

[ "$(id -u)" -ne 0 ] || die "run as a normal user, not root"

config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
ensure_dir "$config_dir"

backup_path "$config_dir/user-dirs.dirs"
backup_path "$config_dir/user-dirs.conf"

cat > "$config_dir/user-dirs.dirs" <<'EOF'
XDG_DOWNLOAD_DIR="$HOME/Downloads"
XDG_DOCUMENTS_DIR="$HOME/Documents"
XDG_MUSIC_DIR="$HOME/Music"
XDG_PICTURES_DIR="$HOME/Pictures"
XDG_VIDEOS_DIR="$HOME/Videos"
EOF

cat > "$config_dir/user-dirs.conf" <<'EOF'
enabled=false
EOF

for dir in Downloads Documents Music Pictures Videos; do
  ensure_dir "$HOME/$dir"
done

echo "done: user directories configured; existing folders left untouched"
