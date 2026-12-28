#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# manifest sanity
awk -F'|' '!/^#/ && NF && NF != 9 { print "bad manifest row: " $0; exit 1 }' "$root/units.tsv"
while IFS='|' read -r unit module _; do
  [[ "$unit" == \#* ]] && continue
  [ -n "$unit" ] || continue
  [ -f "$root/$module/install.sh" ] || { echo "missing installer for $unit"; exit 1; }
  [ -f "$root/$module/setup.sh" ] || { echo "missing setup for $unit"; exit 1; }
done < "$root/units.tsv"

export HOME="$tmp/home"
mkdir -p "$HOME/.config/yazi" "$HOME/.mozilla/firefox/test.default"
echo existing > "$HOME/.config/yazi/old.txt"
printf '[Profile0]\nName=default\nIsRelative=1\nPath=test.default\nDefault=1\n' > "$HOME/.mozilla/firefox/profiles.ini"

apply_all() {
  while IFS='|' read -r unit module app pac aur localp stowdir stowpkgs hook; do
    [[ "$unit" == \#* ]] && continue
    [ -n "$unit" ] || continue
    [ "$hook" = "gtk/setup-gtk.sh" ] && continue
    if [ -z "$app" ]; then
      bash "$root/$module/setup.sh" >/dev/null
    else
      bash "$root/$module/setup.sh" "$app" >/dev/null
    fi
  done < "$root/units.tsv"
}

apply_all
apply_all

[ -d "$HOME/.local/bin" ] && [ ! -L "$HOME/.local/bin" ]
[ -L "$HOME/.local/bin/dispatch" ]
[ -L "$HOME/.config/yazi" ]
[ -f "$HOME/.config/yazi.bak/old.txt" ]
[ -L "$HOME/.config/starship.toml" ]
[ -L "$HOME/.config/qt6ct" ]
[ -L "$HOME/.config/noctalia-niri" ]
[ -L "$HOME/.config/vespertine-niri" ]
[ -L "$HOME/.mozilla/firefox/test.default/chrome" ]
[ "$(grep -c toolkit.legacyUserProfileCustomizations.stylesheets "$HOME/.mozilla/firefox/test.default/user.js")" -eq 1 ]
[ -f "$HOME/.config/user-dirs.dirs" ]
[ -d "$HOME/Downloads" ]

# root flow with stubbed package manager
stub="$tmp/stub"
stub_home="$tmp/roothome"
mkdir -p "$stub" "$stub_home"
cat > "$stub/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'SUDO %s\n' "$*" >> "$STUB_LOG"
if [ "${1:-}" = "-v" ]; then exit 0; fi
exec "$@"
EOF
cat > "$stub/pacman" <<'EOF'
#!/usr/bin/env bash
printf 'PACMAN %s\n' "$*" >> "$STUB_LOG"
exit 0
EOF
cat > "$stub/rizzoo" <<'EOF'
#!/usr/bin/env bash
printf 'RIZZOO %s\n' "$*" >> "$STUB_LOG"
exit 0
EOF
chmod +x "$stub/sudo" "$stub/pacman" "$stub/rizzoo"

export HOME="$stub_home" STUB_LOG="$tmp/stub.log"
: > "$STUB_LOG"
PATH="$stub:$PATH" bash "$root/install.sh" --yes file-management/yazi system-themes/qt >/dev/null
[ -L "$HOME/.config/yazi" ]
[ -L "$HOME/.config/qt6ct" ]
grep -q '^PACMAN -S --needed --noconfirm yazi$' "$STUB_LOG"
grep -q '^RIZZOO -r -o$' "$STUB_LOG"

find "$HOME" -printf '%P %l\n' | sort > "$stub/before"
: > "$STUB_LOG"
PATH="$stub:$PATH" bash "$root/install.sh" --dry-run file-management/yazi system-themes/qt >/dev/null
find "$HOME" -printf '%P %l\n' | sort > "$stub/after"
diff -u "$stub/before" "$stub/after" >/dev/null
[ ! -s "$STUB_LOG" ] || { echo "dry-run invoked commands:"; cat "$STUB_LOG"; exit 1; }

echo "ok: tests passed"
