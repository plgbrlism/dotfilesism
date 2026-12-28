# dotfilesism

Arch-first personal dotfiles. Public configuration lives here; private configuration lives in `dotfiles-priv`.

`nix-hp/` is deprecated and is not used by the Arch installer.

## layout

- `arch-dell/` — Arch packages and dotfiles.
  - `units.tsv` — single manifest for every installable unit, package source, and stow target.
  - `lib.sh` — shared validation, package-install, backup, and stow helpers.
  - `packages/` — local PKGBUILDs for source-built personal projects.
  - `install.sh` — picker + package install + stow driver.
  - `tests/setup.sh` — isolated-home self-check.
- `nix-hp/` — legacy NixOS machine config. Kept only until Arch setup is fully cut over.

## usage

```sh
git clone https://github.com/plgbrlism/dotfilesism ~/dotfilesism
cd ~/dotfilesism/arch-dell

./install.sh --list          # show every unit
./install.sh --dry-run       # preview only; no packages, sudo, backups, or writes
./install.sh                 # fzf picker + gum confirms on a tty
./install.sh --yes           # picker without confirmations
./install.sh --interactive   # force picker even with arguments
./install.sh window-managers terminal-emulator/kitty system-themes/qt
./install.sh window-managers/sway   # one unit; bare module name = whole module
```

Piped or non-tty install with no arguments selects every unit. Each module can also run alone:

```sh
cd arch-dell/window-managers
./install.sh niri              # packages for niri plus its local dependencies
./setup.sh niri                # stow niri and dispatcher
```

`install.sh` checks the manifest and all module scripts before changing anything. It installs missing base tools (`stow`, `git`, `base-devel`, `gum`, `fzf`, and `yay-bin` when needed) only during a real run. It never runs package managers or bootstraps during `--dry-run`.

## source-built packages

Personal projects are built as pinned Arch packages from public GitHub commits:

| package | source |
| --- | --- |
| `rizzoo` | `plgbrlism/rizzoo` |
| `vespertine` | `plgbrlism/vespertine` |
| `driftwm` | `plgbrlism/driftwm` |
| `i3-qol` | `plgbrlism/i3-qol` |

Each PKGBUILD pins `_commit` and `sha256sums`. The installer builds and installs them, and moves old unowned `/usr/local` copies aside first. Manual builds also work on a fresh system:

```sh
cd arch-dell/packages/vespertine
makepkg -si
```

The `vespertine` package intentionally omits the upstream `noctalia` compatibility symlink so it can coexist with the official `noctalia` package. Old unowned files under `/usr/local` that would shadow packaged `/usr/bin` binaries are moved to `*.legacy-bak` before installation.

## categories

- `dynamic-theme-management` — `rizzoo`, regenerates dynamic color files from wallpaper.
- `file-management` — `yazi` config and keymap.
- `integrated-development-env` — `nvim` (LazyVim + calamus) and `zed` settings.
- `monitor-management` — `kanshi` output profiles.
- `shell-prompt` — `starship` with rizzoo variant.
- `shell-startup` — `.profile`, `.zprofile`, `.xprofile`, `.xinitrc`.
- `system-monitor` — `btop` theme hook + `fastfetch` art and presets.
- `system-themes` — `qt` (qt5ct/qt6ct/Kvantum), `gtk` (MacTahoe clone + reload helper), `firefox` chrome.
- `terminal-emulator` — `foot` and `kitty`.
- `text-editor` — `micro` settings, bindings, calamus variants.
- `wayland-desktop-shell` — `dms-sway`, `noctalia`, `noctalia-niri`, `noctalia-sway`, `noctalia-drift`, `vespertine-niri`.
- `window-managers` — `niri`, `sway` (swayfx), `umbriel`, `drift`; always stows dispatcher helper.
- `xdg-desktop-portal-management` — portal configs and safe `xdg-user-directories` setup.

Shell configurations (`fish`, `zsh`) and personal git/SSH/scripts/notes live in the private dotfiles repo. The public installer never reads the private repo.

## safety and generated files

- Existing real files, symlinks, and directories that conflict with a stow package are moved to `*.bak`, then `*.bak.1`, etc. Nothing is overwritten.
- `~/.local/bin` is kept as a real directory; the dispatcher is a file symlink inside it, not a folded directory symlink.
- `system-themes/gtk/setup-gtk.sh` clones the upstream theme into `~/.local/share/mac-tahoe/MacTahoe-gtk-theme` and installs `reload.sh` beside it. It uses HTTPS only and does not delete unrelated themes.
- `system-themes/firefox/setup-firefox.sh` only updates the default Firefox profile(s) found in `~/.mozilla/firefox/profiles.ini`, backs up an existing `chrome` directory, and adds the stylesheet preference if missing.
- `xdg-user-directories` writes only user config under `~/.config` and creates missing folders. It never runs `rm` and never edits `/etc/xdg`.

Rizzoo-generated outputs (`dynamic*`, palettes, `layout.kdl`, nvim `palette.lua`, etc.) are ignored and created by `rizzoo -r -o`. The installer runs that after theme-related units are installed when `rizzoo` is available. Run it manually whenever changing wallpaper or if a theme file is missing.

## self-check

```sh
./arch-dell/tests/setup.sh
```

The check uses a temporary `$HOME`; it does not touch the real home directory or install packages.
