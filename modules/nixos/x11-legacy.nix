{ config, lib, ... }:

{
  options.arzon.x11Legacy.enable = lib.mkEnableOption "legacy X11 + bspwm session support";

  config = lib.mkMerge [
    # Propagate the host flag to Home Manager so toggling arzon.x11Legacy.enable
    # enables or disables both NixOS services and Home Manager X11 packages/dotfiles.
    {
      home-manager.sharedModules = [
        {
          arzon.x11Legacy.enable = lib.mkDefault config.arzon.x11Legacy.enable;
        }
      ];
    }

    (lib.mkIf config.arzon.x11Legacy.enable {
      services.xserver = {
        enable = true;
        windowManager.bspwm.enable = true;

        # Brazilian ABNT2 keyboard layout for X11
        xkb = {
          layout = "br";
          variant = "";
        };
      };

      # Allow i3lock (X11) to authenticate via PAM
      security.pam.services.i3lock.enable = true;
    })
  ];
}
