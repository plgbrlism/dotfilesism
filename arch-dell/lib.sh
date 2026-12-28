#!/usr/bin/env bash
# Shared helpers for arch-dell module installers and the main installer.

_dotfiles_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_dotfiles_manifest="$_dotfiles_root/units.tsv"

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

unit_exists() {
  awk -F'|' -v u="$1" '!/^#/ && NF && $1 == u { found = 1; exit } END { exit !found }' "$_dotfiles_manifest"
}

unit_field() {
  awk -F'|' -v u="$1" -v c="$2" '!/^#/ && NF && $1 == u { print $c; found = 1; exit } END { exit !found }' "$_dotfiles_manifest"
}

list_units() {
  awk -F'|' '!/^#/ && NF { print $1 }' "$_dotfiles_manifest"
}

list_modules() {
  awk -F'|' '!/^#/ && NF && !seen[$2]++ { print $2 }' "$_dotfiles_manifest"
}

module_units() {
  awk -F'|' -v m="$1" '!/^#/ && NF && $2 == m { print $1 }' "$_dotfiles_manifest"
}

resolve_units() {
  local -n out=$1
  local module=$2
  shift 2
  out=()

  if [ "$#" -eq 0 ]; then
    mapfile -t out < <(module_units "$module")
    [ "${#out[@]}" -gt 0 ] || die "no units found for module '$module'"
    return 0
  fi

  local app unit
  for app in "$@"; do
    unit=$(awk -F'|' -v m="$module" -v a="$app" '!/^#/ && NF && $2 == m && $3 == a { print $1; exit }' "$_dotfiles_manifest")
    [ -n "$unit" ] || die "unknown app '$app' for module '$module'"
    out+=("$unit")
  done
}

pkg_install() {
  [ "$#" -eq 0 ] && return 0
  command -v pacman >/dev/null || die "pacman required"
  printf 'pacman: %s\n' "$*"
  sudo pacman -S --needed --noconfirm "$@"
}

aur_install() {
  [ "$#" -eq 0 ] && return 0
  command -v yay >/dev/null || die "yay missing; run arch-dell/install.sh or install yay-bin first"
  printf 'aur: %s\n' "$*"
  yay -S --needed --noconfirm "$@"
}

migrate_system_path() {
  local path=$1
  if [ -e "$path" ] || [ -L "$path" ]; then
    if ! pacman -Qoq "$path" >/dev/null 2>&1; then
      local backup="${path}.legacy-bak" n=1
      while [ -e "$backup" ] || [ -L "$backup" ]; do
        backup="${path}.legacy-bak.${n}"
        n=$((n + 1))
      done
      sudo mv -- "$path" "$backup"
      echo "legacy backup: $path -> $backup"
    fi
  fi
}

migrate_legacy_package() {
  local name=$1 pkgfile=$2 rel target legacy
  while IFS= read -r rel; do
    rel=${rel#./}
    [ -n "$rel" ] || continue
    case "$rel" in
      */) continue ;;
    esac
    target="/$rel"
    migrate_system_path "$target"
    if [[ "$rel" == usr/* ]]; then
      legacy="/usr/local/${rel#usr/}"
      migrate_system_path "$legacy"
    fi
  done < <(bsdtar -tf "$pkgfile")

  # The old source-built vespertine install left a compatibility symlink here.
  if [ "$name" = "vespertine" ]; then
    migrate_system_path /usr/local/bin/noctalia
  fi
}

local_pkg_install() {
  [ "$#" -eq 0 ] && return 0
  [ "$(id -u)" -ne 0 ] || die "run local package builds as a normal user, not root"
  command -v pacman >/dev/null || die "pacman required"
  command -v makepkg >/dev/null || die "makepkg missing; install base-devel first"
  command -v bsdtar >/dev/null || die "bsdtar missing; install libarchive first"

  local name dir version installed pkgfile
  for name in "$@"; do
    dir="$_dotfiles_root/packages/$name"
    [ -f "$dir/PKGBUILD" ] || die "missing local package: packages/$name/PKGBUILD"
    version=$(cd "$dir" && bash -c 'set -e; source PKGBUILD; printf "%s-%s" "$pkgver" "$pkgrel"')

    if pacman -Q "$name" >/dev/null 2>&1; then
      installed=$(pacman -Q "$name" | awk '{print $2}')
      if [ "$installed" = "$version" ]; then
        printf 'local: %s %s already installed\n' "$name" "$version"
        continue
      fi
    fi

    printf 'local: building %s %s\n' "$name" "$version"
    (cd "$dir" && makepkg -f -s --noconfirm)

    pkgfile=$(find "$dir" -maxdepth 1 -type f -name "$name-$version-*.pkg.tar.*" ! -name '*.sig' | sort | tail -n1)
    [ -n "$pkgfile" ] || die "built package not found for $name $version"

    sudo -v
    migrate_legacy_package "$name" "$pkgfile"
    sudo pacman -U --needed --noconfirm "$pkgfile"
  done
}

module_install() {
  local module=$1
  shift
  local units=()
  resolve_units units "$module" "$@"

  local unit pac aur localp arr
  for unit in "${units[@]}"; do
    pac=$(unit_field "$unit" 4)
    aur=$(unit_field "$unit" 5)
    localp=$(unit_field "$unit" 6)

    if [ "$pac" != "-" ]; then
      read -r -a arr <<< "$pac"
      pkg_install "${arr[@]}"
    fi
    if [ "$aur" != "-" ]; then
      read -r -a arr <<< "$aur"
      aur_install "${arr[@]}"
    fi
    if [ "$localp" != "-" ]; then
      read -r -a arr <<< "$localp"
      local_pkg_install "${arr[@]}"
    fi
  done
}

backup_move() {
  local path=$1 force=${2:-0}
  if [ ! -e "$path" ] && [ ! -L "$path" ]; then
    return 0
  fi

  if [ "$force" -eq 0 ] && [ -L "$path" ]; then
    local target
    target=$(readlink -f -- "$path" 2>/dev/null || true)
    case "$target" in
      "$_dotfiles_root" | "$_dotfiles_root"/*) return 0 ;;
    esac
  fi

  local backup="${path}.bak" n=1
  while [ -e "$backup" ] || [ -L "$backup" ]; do
    backup="${path}.bak.${n}"
    n=$((n + 1))
  done
  mv -- "$path" "$backup"
  printf 'backup: %s -> %s\n' "$path" "$backup"
}

backup_path() {
  backup_move "$1" 0
}

ensure_dir() {
  [ -d "$1" ] || mkdir -p "$1"
}

ensure_real_dir() {
  local path=$1
  if [ -L "$path" ] || { [ -e "$path" ] && [ ! -d "$path" ]; }; then
    backup_move "$path" 1
  fi
  [ -d "$path" ] || mkdir -p "$path"
}

prepare_stow_package() {
  local pkgdir=$1 target_home=$2
  local entry name

  local had_nullglob=0 had_dotglob=0
  if shopt -q nullglob; then had_nullglob=1; fi
  if shopt -q dotglob; then had_dotglob=1; fi
  shopt -s nullglob dotglob

  for entry in "$pkgdir"/*; do
    name=${entry##*/}
    [ "$name" = ".gitignore" ] && continue

    if [ "$name" = ".config" ] && [ -d "$entry" ]; then
      ensure_dir "$target_home/.config"
      local child cname
      for child in "$entry"/*; do
        cname=${child##*/}
        [ "$cname" = ".gitignore" ] && continue
        backup_path "$target_home/.config/$cname"
      done
    elif [ "$name" = ".local" ] && [ -d "$entry" ]; then
      ensure_dir "$target_home/.local"
      local sub sname
      for sub in "$entry"/*; do
        sname=${sub##*/}
        if [ "$sname" = "bin" ] && [ -d "$sub" ]; then
          ensure_real_dir "$target_home/.local/bin"
          local leaf lname
          for leaf in "$sub"/*; do
            lname=${leaf##*/}
            backup_path "$target_home/.local/bin/$lname"
          done
        elif [ -d "$sub" ]; then
          ensure_dir "$target_home/.local/$sname"
          local leaf2 lname2
          for leaf2 in "$sub"/*; do
            lname2=${leaf2##*/}
            backup_path "$target_home/.local/$sname/$lname2"
          done
        else
          backup_path "$target_home/.local/$sname"
        fi
      done
    else
      backup_path "$target_home/$name"
    fi
  done

  if [ "$had_nullglob" -eq 0 ]; then shopt -u nullglob; fi
  if [ "$had_dotglob" -eq 0 ]; then shopt -u dotglob; fi
}

setup_stow_to() {
  local target_home=$1 module=$2 stowdir=$3
  shift 3
  local pkgs=("$@")
  [ "${#pkgs[@]}" -gt 0 ] || return 0
  command -v stow >/dev/null || die "stow missing"
  [ -d "$target_home" ] || die "stow target does not exist: $target_home"

  local base="$_dotfiles_root/$module/$stowdir"
  local pkg
  for pkg in "${pkgs[@]}"; do
    [ -d "$base/$pkg" ] || die "missing stow package: $module/$stowdir/$pkg"
    prepare_stow_package "$base/$pkg" "$target_home"
  done

  (cd "$base" && stow --restow --target="$target_home" --ignore='\.gitignore' "${pkgs[@]}")
  printf 'stowed: %s\n' "${pkgs[*]}"
}

setup_stow() {
  local module=$1 stowdir=$2
  shift 2
  setup_stow_to "$HOME" "$module" "$stowdir" "$@"
}

module_setup() {
  local module=$1
  shift
  local units=()
  resolve_units units "$module" "$@"

  local unit hook stowdir stowpkgs
  local pkgs=()
  for unit in "${units[@]}"; do
    hook=$(unit_field "$unit" 9)
    if [ "$hook" != "-" ]; then
      local script="$_dotfiles_root/$module/$hook"
      [ -f "$script" ] || die "missing setup hook: $module/$hook"
      bash "$script"
      continue
    fi

    stowdir=$(unit_field "$unit" 7)
    stowpkgs=$(unit_field "$unit" 8)
    if [ "$stowdir" = "-" ] || [ "$stowpkgs" = "-" ]; then
      die "no stow packages or setup hook for $unit"
    fi
    read -r -a pkgs <<< "$stowpkgs"
    setup_stow "$module" "$stowdir" "${pkgs[@]}"
  done
}
