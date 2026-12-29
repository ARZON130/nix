# arzon130

My NixOS + Hyprland dotfiles using Flakes, Home Manager, and a custom Quickshell setup.

## Stack

- **OS:** NixOS 26.05 (Flakes), Home Manager, `nh`, CachyOS kernel (`lto-x86_64-v3`)
- **WM:** Hyprland (Direct Scanout, VRR, Hyprspace)
- **Shell:** Quickshell (Qt 6.11) — bar, Control Center, PipeWire mixer, media player, notifications, Settings Hub, launcher/dock, lock screen, screenshot overlay, desktop widgets
- **Theming:** `apply-palette.sh` (`matugen` + 7 presets), GTK3/GTK4 live CSS reload patches, dynamic Nautilus folder icons
- **Terminal:** Alacritty, Zsh, Starship, `eza`, `bat`, `ripgrep`, `fd`, `yazi`
- **Capture & Media:** `grim`, `slurp`, `satty`, `tesseract`, `zbar`, `gpu-screen-recorder`, `cliphist`, `mpv`, `yt-dlp`, `playerctl`, `cava`, PipeWire, KDE Connect, Tailscale

Packages and system modules live in Nix, while `modules/home/dots/` is linked via `mkOutOfStoreSymlink` so config edits apply live without rebuilding.

## Structure

~~~text
.
├── flake.nix
├── flake.lock
├── hosts/arzon130/
│   ├── configuration.nix            # Kernel, boot, PipeWire, Hyprland, Steam, SSH, nh
│   └── hardware-configuration.nix   # Machine-specific mounts and kernel modules
├── modules/
│   ├── nixos/
│   │   ├── gtk-overlay.nix          # GTK3/GTK4 live gtk.css reload
│   │   ├── patches/                 # GFileMonitor patches for GTK3/GTK4
│   │   ├── performance.nix          # zram, AMD GPU, GameMode, PipeWire, sysctl, oomd
│   │   └── tailscale.nix            # Tailscale/Taildrop
│   └── home/
│       ├── home.nix                 # Zsh, Starship, mpv, GTK/Qt, symlinks, state seed
│       ├── packages.nix             # User packages, CLI tools, fonts, themes
│       ├── quickshell.nix           # Quickshell Qt6 wrapper + config symlink
│       ├── hypr-plugins.nix         # Hyprspace config
│       └── dots/                    # Mutable configs (symlinked to ~/.config)
│           ├── alacritty/
│           ├── fastfetch/
│           ├── hypr/
│           ├── nautilus/
│           ├── nvim/
│           ├── quickshell/
│           └── rofi/
└── .agents/                         # Local maintenance rules and scripts
~~~

## Usage

~~~bash
# NixOS + Home Manager
nh os switch ~/arzon130 -H arzon130

# Home Manager only
nh home switch ~/arzon130 -c arzon130

# Reload mutable dotfiles without rebuilding
hyprctl reload
~/.config/hypr/scripts/shell-ipc.sh reload
~~~

## Notes for Reusing

- Replace `hosts/arzon130/hardware-configuration.nix` with your own.
- Swap `arzon130` in `flake.nix`, `hosts/arzon130/configuration.nix`, `modules/home/home.nix`, `modules/nixos/tailscale.nix`, and `XCURSOR_PATH` in `modules/home/dots/hypr/hyprland.conf`.
- Adjust the CachyOS `x86_64-v3` kernel (`configuration.nix`) and `amdgpu` initrd option (`modules/nixos/performance.nix`) for your CPU/GPU.
- Update `monitor =` and tablet settings in `hyprland.conf`, plus `DP_SPEC` / `HDMI_*` in `modules/home/dots/quickshell/scripts/huion-ctl.sh`.
- `PasswordAuthentication` is set to `true` in `configuration.nix`; change it to `false` if exposing SSH externally.
