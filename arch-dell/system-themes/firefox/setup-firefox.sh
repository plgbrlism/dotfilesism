#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/lib.sh"

profiles_ini="$HOME/.mozilla/firefox/profiles.ini"
if [ ! -f "$profiles_ini" ]; then
  echo "note: no Firefox profiles.ini at $profiles_ini; skipping firefox theme"
  exit 0
fi

mapfile -t profiles < <(awk -F'=' '
  function value() { return substr($0, index($0, "=") + 1) }
  /^\[/ {
    section = $0
    path = ""
    is_relative = "1"
    next
  }
  $1 == "Path" { path = value() }
  $1 == "IsRelative" { is_relative = value() }
  $1 == "Default" {
    v = value()
    if (section ~ /^\[Profile/ && v == "1" && path != "") {
      print is_relative "|" path
    } else if (section ~ /^\[Install/ && v != "") {
      print "1|" v
    }
  }
' "$profiles_ini")

[ "${#profiles[@]}" -gt 0 ] || {
  echo "note: no default Firefox profile found; skipping firefox theme"
  exit 0
}

seen_profiles=()
for entry in "${profiles[@]}"; do
  is_relative=${entry%%|*}
  rel_path=${entry#*|}
  if [ "$is_relative" = "1" ]; then
    profile_dir="$HOME/.mozilla/firefox/$rel_path"
  else
    profile_dir="$rel_path"
  fi
  [ -d "$profile_dir" ] || continue

  duplicate=0
  for seen in "${seen_profiles[@]}"; do
    if [ "$seen" = "$profile_dir" ]; then
      duplicate=1
      break
    fi
  done
  [ "$duplicate" -eq 0 ] || continue
  seen_profiles+=("$profile_dir")

  echo "firefox profile: $profile_dir"
  setup_stow_to "$profile_dir" system-themes . firefox

  user_js="$profile_dir/user.js"
  if ! grep -q 'toolkit.legacyUserProfileCustomizations.stylesheets' "$user_js" 2>/dev/null; then
    printf '\nuser_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);\n' >> "$user_js"
  fi
done
