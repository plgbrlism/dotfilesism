#!/usr/bin/env bash
set -euo pipefail

# installer animation uses setterm, needs TERM in terminfo; no real tty here, so honest 'dumb'
export TERM="${TERM:-dumb}"

theme_dir="${MACTAHOE_THEME_DIR:-$HOME/.local/share/mac-tahoe/MacTahoe-gtk-theme}"
colors_file="${MACTAHOE_COLORS_FILE:-$HOME/.cache/rizzoo/mac-tahoe/_colors.scss}"

[ -x "$theme_dir/parse-sass.sh" ] || {
  echo "note: MacTahoe theme source missing at $theme_dir"
  exit 0
}

if [ -f "$colors_file" ]; then
  install -m 644 "$colors_file" "$theme_dir/src/sass/_colors.scss"
fi

cd "$theme_dir"
./parse-sass.sh
rc=0
./install.sh -n Mac -d "$HOME/.themes" -c dark -o normal -l -f --darker || rc=$?
systemctl --user restart xdg-desktop-portal-gtk 2>/dev/null || true
exit "$rc"
