# nix

My personal NixOS configuration, managed with **Flakes** and **Home Manager**.

This repo is where I keep my daily-driver desktop setup, dotfiles, and custom scripts versioned so I can experiment freely without breaking things permanently.

## Branches

- **`bspwm`** — Stable X11 daily-driver setup (current backup).
- **`hyprland`** — Work-in-progress Wayland migration.

## Desktop Stack (`bspwm`)

| Component | Tool |
| :--- | :--- |
| **OS** | NixOS (Flakes + Home Manager) |
| **Window Manager** | `bspwm` + `sxhkd` |
| **Compositor** | `picom` |
| **Bar & Widgets** | `polybar` + `eww` (custom control center, themes, notifications & screenshot menu) |
| **Launcher & Notifications** | `rofi` + `dunst` |
| **Terminal** | `alacritty` |
| **Theming** | `pywal` dynamic color schemes |

## Repository Structure

```text
.
├── flake.nix                  # Flake entry point and inputs
├── flake.lock                 # Pinned dependency versions
├── hosts/
│   └── arzon130/              # System-level NixOS & hardware config
└── modules/
    └── home/                  # Home Manager config, packages & dotfiles
        ├── home.nix
        ├── packages.nix
        └── dots/              # bspwm, eww, polybar, picom, rofi, dunst, alacritty, wal
```

## Applying the Configuration

Clone the repository and rebuild the system using the `arzon130` host target:

```bash
sudo nixos-rebuild switch --flake ~/arzon130#arzon130
```

> **Note:** Since this is a Git-backed flake, remember to run `git add .` before rebuilding whenever you create new files.
