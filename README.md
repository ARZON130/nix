# nix

My NixOS config using Flakes and Home Manager.

I'm currently running **Hyprland** as my main setup. The old X11 config (`bspwm` + `polybar`) is still around on the `bspwm` branch as a backup.

## What's in here

- **WM:** Hyprland
- **Bar & widgets:** Waybar + custom Eww popups (control center, settings hub, media player, notifications, screenshot menu)
- **Launcher & notifications:** Rofi, Dunst
- **Terminal & shell:** Alacritty, Zsh + Starship
- **Capture:** `grim` + `slurp` + `satty`, `gpu-screen-recorder` (recording & 45s replay buffer)
- **Rebuild tool:** `nh`

## Layout

- `flake.nix`: flake inputs and `arzon130` host config
- `hosts/arzon130/`: system-level NixOS and hardware config
- `modules/home/`: Home Manager setup, packages, and raw dotfiles inside `dots/`

## Rebuilding

```bash
nh os switch ~/arzon130 -H arzon130
```

Or without `nh`:

```bash
sudo nixos-rebuild switch --flake ~/arzon130#arzon130
```
