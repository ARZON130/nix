{ config, lib, ... }:

{
  options.arzon.shell = lib.mkOption {
    type = lib.types.enum [ "eww" "quickshell" ];
    default = "eww";
    description = "Active Wayland desktop shell ('eww' for Waybar + Eww + Rofi, or 'quickshell' for Arzon Quickshell).";
  };

  config = {
    home-manager.sharedModules = [
      {
        arzon.shell = lib.mkDefault config.arzon.shell;
      }
    ];
  };
}
