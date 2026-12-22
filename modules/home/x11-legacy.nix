{ config, lib, pkgs, ... }:

{
  options.arzon.x11Legacy.enable = lib.mkEnableOption "legacy X11 + bspwm user packages and dotfiles";

  config = lib.mkIf config.arzon.x11Legacy.enable {
    home.packages = with pkgs; [
      # === Window Manager & Desktop Shell (X11 / bspwm) ===
      bspwm
      sxhkd
      polybarFull
      picom

      # === X11 Clipboard & Display Management ===
      xclip
      xrandr
      xset
      xprop
      xdpyinfo
      xsetroot
      xkill
      xinit
      xauth
      xhost
      autorandr

      # === X11 Wallpaper, Lock & Screenshots ===
      nitrogen
      feh
      i3lock
      maim
      slop
      xcolor
      xdotool
    ];

    # Keep ~/.config/eww always linked in home.nix because eww-wayland imports
    # ../eww/eww.scss and calls shared scripts under ~/.config/eww/scripts/.
    home.file = {
      ".config/bspwm".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/bspwm";

      ".config/picom".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/picom";

      ".config/polybar".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/polybar";

      ".config/sxhkd".source =
        config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/sxhkd";
    };
  };
}
