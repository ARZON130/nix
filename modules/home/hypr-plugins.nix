# Plugins declarativos do Hyprland compilados contra a mesma revisão do nixpkgs.
# Gera `~/.config/arzon/hypr-plugins.conf` (importado pelo `hyprland.conf`) com Hyprspace.
{ pkgs, ... }:

let
  # Flip to false (or comment out ./hypr-plugins.nix in home.nix) to disable Hyprspace cleanly.
  enableHyprspace = true;
in
{
  # Declaratively expose Hyprland plugins outside ~/.config/hypr (which is an out-of-store symlink).
  # Loaded via `source = ~/.config/arzon/hypr-plugins.conf` in hyprland.conf.
  # `force = true` allows Home Manager to replace any initial placeholder file cleanly on switch.
  xdg.configFile."arzon/hypr-plugins.conf" = {
    force = true;
    text =
      if enableHyprspace then ''
        # Managed declaratively by Home Manager (modules/home/hypr-plugins.nix).
        # Built against pkgs.hyprland from the pinned nixpkgs revision (guaranteed ABI match).
        plugin = ${pkgs.hyprlandPlugins.hyprspace}/lib/libhyprspace.so
      '' else ''
        # Hyprland plugins disabled (enableHyprspace = false).
      '';
  };
}
