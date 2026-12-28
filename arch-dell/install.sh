#!/usr/bin/env bash
# arch-dell installer: fzf unit picker, then module install.sh (packages) + setup.sh (stow/hooks).
# usage: ./install.sh [--list] [--dry-run] [--yes] [--interactive] [module/app ...]
# no args on a tty = picker. bare module name = whole module. piped = everything.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$root"
# shellcheck source=lib.sh
source "$root/lib.sh"

tty=0
[ -t 0 ] && [ -t 1 ] && tty=1

dry=0
yes=0
force_pick=0
describe=""
given=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    -h | --help)
      sed -n '2,4p' "$0"
      exit 0
      ;;
    --list)
      list_units
      exit 0
      ;;
    --describe)
      [ "$#" -ge 2 ] || die "--describe needs a unit name"
      describe=$2
      shift 2
      ;;
    --dry-run)
      dry=1
      shift
      ;;
    --yes)
      yes=1
      shift
      ;;
    --interactive)
      force_pick=1
      shift
      ;;
    *)
      given+=("$1")
      shift
      ;;
  esac
done

if [ -n "$describe" ]; then
  unit_exists "$describe" || die "unknown unit '$describe'"
  pac=$(unit_field "$describe" 4)
  aur=$(unit_field "$describe" 5)
  localp=$(unit_field "$describe" 6)
  stowdir=$(unit_field "$describe" 7)
  stowpkgs=$(unit_field "$describe" 8)
  hook=$(unit_field "$describe" 9)
  printf 'pacman: %s\n' "$([ "$pac" = "-" ] && echo none || echo "$pac")"
  printf 'aur: %s\n' "$([ "$aur" = "-" ] && echo none || echo "$aur")"
  printf 'local: %s\n' "$([ "$localp" = "-" ] && echo none || echo "$localp")"
  if [ "$stowdir" != "-" ]; then
    printf 'stow: %s (%s)\n' "$stowpkgs" "$stowdir"
  else
    printf 'stow: none\n'
  fi
  if [ "$hook" != "-" ]; then
    printf 'setup: %s\n' "$hook"
  fi
  exit 0
fi

command -v pacman >/dev/null || die "arch/pacman required"
[ "$(id -u)" -ne 0 ] || die "run as a normal user, not root"

all_units=()
mapfile -t all_units < <(list_units)
mods=()
mapfile -t mods < <(list_modules)

picker_needed=0
if [ "$force_pick" -eq 1 ]; then
  picker_needed=1
elif [ "${#given[@]}" -eq 0 ] && [ "$tty" -eq 1 ]; then
  picker_needed=1
fi

confirm() {
  if command -v gum >/dev/null 2>&1; then
    gum confirm "$1"
  else
    local answer
    read -r -p "$1 [y/N] " answer || return 1
    [[ "$answer" =~ ^[Yy]$ ]]
  fi
}

if [ "$picker_needed" -eq 1 ]; then
  [ "$tty" -eq 1 ] || die "picker needs a tty, pass units explicitly (see --list)"
  if [ "$dry" -eq 1 ]; then
    command -v fzf >/dev/null || die "dry-run: fzf missing for picker; pass units explicitly (see --list)"
    command -v gum >/dev/null || die "dry-run: gum missing for picker; pass units explicitly (see --list)"
  else
    for dep in fzf gum; do
      command -v "$dep" >/dev/null || sudo pacman -S --needed --noconfirm "$dep"
    done
  fi
fi

picks=()
if [ "$picker_needed" -eq 1 ]; then
  preview_cmd="$(printf '%q --describe {}' "$root/install.sh")"
  while true; do
    mapfile -t picks < <(printf '%s\n' "${all_units[@]}" \
      | SHELL=/bin/bash fzf --multi --bind 'load:select-all,ctrl-a:select-all,ctrl-d:deselect-all' \
            --header 'tab toggles, ctrl-a all, ctrl-d none, enter confirms' \
            --preview "$preview_cmd" \
            --preview-window 'right,45%,wrap' || true)
    [ "${#picks[@]}" -gt 0 ] || { echo "aborted: nothing picked"; exit 0; }
    [ "$yes" -eq 1 ] && break
    confirm "install ${#picks[@]} units: ${picks[*]}?" && break
    picks=()
    confirm "pick again?" || { echo "aborted"; exit 0; }
  done
  for p in "${picks[@]}"; do
    unit_exists "$p" || die "unknown entry '$p' (see --list)"
  done
else
  expand_pick() {
    local arg=$1 u m
    for u in "${all_units[@]}"; do
      if [ "$arg" = "$u" ]; then
        picks+=("$u")
        return 0
      fi
    done
    for m in "${mods[@]}"; do
      if [ "$arg" = "$m" ]; then
        while IFS= read -r u; do
          picks+=("$u")
        done < <(module_units "$m")
        return 0
      fi
    done
    die "unknown entry '$arg' (see --list)"
  }

  if [ "${#given[@]}" -gt 0 ]; then
    for arg in "${given[@]}"; do
      expand_pick "$arg"
    done
  else
    picks=("${all_units[@]}")
  fi
  [ "${#picks[@]}" -gt 0 ] || { echo "aborted: nothing picked"; exit 0; }
fi

# de-duplicate while keeping the first occurrence
deduped=()
for p in "${picks[@]}"; do
  seen=0
  for q in "${deduped[@]}"; do
    if [ "$p" = "$q" ]; then
      seen=1
      break
    fi
  done
  [ "$seen" -eq 1 ] || deduped+=("$p")
done
picks=("${deduped[@]}")

need_yay=0
need_local=0
need_rizzoo=0
need_pkgs=0
for p in "${picks[@]}"; do
  pac=$(unit_field "$p" 4)
  aur=$(unit_field "$p" 5)
  localp=$(unit_field "$p" 6)
  stowpkgs=$(unit_field "$p" 8)
  hook=$(unit_field "$p" 9)
  [ "$pac" = "-" ] || need_pkgs=1
  [ "$aur" = "-" ] || { need_pkgs=1; need_yay=1; }
  [ "$localp" = "-" ] || { need_pkgs=1; need_local=1; }
  case "$p" in
    dynamic-theme-management/* | terminal-emulator/* | text-editor/* | shell-prompt/* | \
      system-monitor/btop | system-themes/* | wayland-desktop-shell/* | window-managers/* | \
      integrated-development-env/nvim | integrated-development-env/zed)
      need_rizzoo=1
      ;;
  esac
done

need_stow=0
need_git=0
for p in "${picks[@]}"; do
  stowpkgs=$(unit_field "$p" 8)
  hook=$(unit_field "$p" 9)
  [ "$stowpkgs" = "-" ] || need_stow=1
  [ "$hook" = "gtk/setup-gtk.sh" ] && need_git=1
done

for m in "${mods[@]}"; do
  selected=0
  for p in "${picks[@]}"; do
    if [ "$(unit_field "$p" 2)" = "$m" ]; then
      selected=1
      break
    fi
  done
  [ "$selected" -eq 0 ] && continue
  [ -f "$root/$m/install.sh" ] || die "missing module installer: $m/install.sh"
  [ -f "$root/$m/setup.sh" ] || die "missing module setup: $m/setup.sh"
done

missing=()
if [ "$need_stow" -eq 1 ] && ! command -v stow >/dev/null 2>&1; then
  missing+=(stow)
fi
if [ "$need_local" -eq 1 ] && ! pacman -Q base-devel >/dev/null 2>&1; then
  missing+=(base-devel)
fi
if [ "$need_yay" -eq 1 ] && ! command -v yay >/dev/null 2>&1; then
  if ! pacman -Q base-devel >/dev/null 2>&1; then
    missing+=(base-devel)
  fi
  if ! command -v git >/dev/null 2>&1; then
    missing+=(git)
  fi
fi
if [ "$need_git" -eq 1 ] && ! command -v git >/dev/null 2>&1; then
  missing+=(git)
fi
if [ "${#missing[@]}" -gt 0 ]; then
  mapfile -t missing < <(printf '%s\n' "${missing[@]}" | awk '!seen[$0]++')
fi

yay_bootstrap=0
if [ "$need_yay" -eq 1 ] && ! command -v yay >/dev/null 2>&1; then
  yay_bootstrap=1
fi

need_sudo=0
if [ "$need_pkgs" -eq 1 ] || [ "${#missing[@]}" -gt 0 ] || [ "$yay_bootstrap" -eq 1 ]; then
  need_sudo=1
fi

if [ "$dry" -eq 1 ]; then
  if [ "${#missing[@]}" -gt 0 ]; then
    printf 'would install base packages: %s\n' "${missing[*]}"
  fi
  if [ "$yay_bootstrap" -eq 1 ]; then
    echo "would bootstrap: yay-bin"
  fi
  for m in "${mods[@]}"; do
    module_has_empty=0
    mod_apps=()
    for p in "${picks[@]}"; do
      [ "$(unit_field "$p" 2)" = "$m" ] || continue
      app=$(unit_field "$p" 3)
      if [ -z "$app" ]; then
        module_has_empty=1
      else
        mod_apps+=("$app")
      fi
    done
    [ "${#mod_apps[@]}" -gt 0 ] || [ "$module_has_empty" -eq 1 ] || continue
    printf '== %s\n' "$m"
    if [ "$module_has_empty" -eq 1 ]; then
      echo "would run: $m/install.sh + $m/setup.sh (all)"
    else
      printf 'would run: %s/install.sh %s + %s/setup.sh %s\n' "$m" "${mod_apps[*]}" "$m" "${mod_apps[*]}"
    fi
  done
  printf 'done (dry-run): %s\n' "${picks[*]}"
  exit 0
fi

if [ "$need_sudo" -eq 1 ]; then
  sudo -v
fi

if [ "${#missing[@]}" -gt 0 ]; then
  printf 'installing base packages: %s\n' "${missing[*]}"
  sudo pacman -S --needed --noconfirm "${missing[@]}"
fi

if [ "$yay_bootstrap" -eq 1 ]; then
  if [ "$tty" -eq 1 ] && [ "$yes" -eq 0 ]; then
    confirm "aur packages needed, bootstrap yay-bin?" || die "aborted: yay required"
  fi
  echo "bootstrap: installing yay-bin..."
  tmp_yay=$(mktemp -d)
  trap 'rm -rf "$tmp_yay"' EXIT
  git clone https://aur.archlinux.org/yay-bin.git "$tmp_yay/yay-bin"
  (cd "$tmp_yay/yay-bin" && makepkg -si --noconfirm)
  rm -rf "$tmp_yay"
  trap - EXIT
fi

for m in "${mods[@]}"; do
  module_has_empty=0
  mod_apps=()
  for p in "${picks[@]}"; do
    [ "$(unit_field "$p" 2)" = "$m" ] || continue
    app=$(unit_field "$p" 3)
    if [ -z "$app" ]; then
      module_has_empty=1
    else
      mod_apps+=("$app")
    fi
  done
  [ "${#mod_apps[@]}" -gt 0 ] || [ "$module_has_empty" -eq 1 ] || continue
  printf '\n== %s\n' "$m"
  if [ "$module_has_empty" -eq 1 ]; then
    bash "$m/install.sh"
    bash "$m/setup.sh"
  else
    bash "$m/install.sh" "${mod_apps[@]}"
    bash "$m/setup.sh" "${mod_apps[@]}"
  fi
done

echo "done: ${picks[*]}"

if [ "$need_rizzoo" -eq 1 ]; then
  if command -v rizzoo >/dev/null 2>&1; then
    echo "regen: rizzoo -r -o"
    rizzoo -r -o || echo "note: rizzoo regen failed, run rizzoo -r -o by hand"
  else
    echo "note: rizzoo missing, generated theme files skipped"
  fi
fi
