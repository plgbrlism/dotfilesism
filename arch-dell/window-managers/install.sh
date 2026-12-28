#!/usr/bin/env bash
set -euo pipefail
# usage: ./install.sh [niri] [sway] [umbriel] — no args = all. dispatcher needs no packages.
# pkgs: niri swaylock grim slurp wl-clipboard xwayland-satellite xorg-xwayland | aur: swayfx umbriel-git xdg-desktop-portal-umbriel-git
apps=("$@"); [ "$#" -eq 0 ] && apps=(niri sway umbriel)
# shared capture + xwayland tools
sudo pacman -S --needed --noconfirm grim slurp wl-clipboard xwayland-satellite xorg-xwayland
for a in "${apps[@]}"; do
  case "$a" in
    niri) sudo pacman -S --needed --noconfirm niri ;;
    sway)
      sudo pacman -S --needed --noconfirm swaylock
      command -v yay >/dev/null || { echo "error: yay missing" >&2; exit 1; }
      yay -S --needed --noconfirm swayfx
      ;;
    umbriel)
      command -v yay >/dev/null || { echo "error: yay missing" >&2; exit 1; }
      yay -S --needed --noconfirm umbriel-git xdg-desktop-portal-umbriel-git
      ;;
    *) echo "error: unknown app '$a' (niri sway umbriel)" >&2; exit 1 ;;
  esac
done
