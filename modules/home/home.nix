{ config, pkgs, ... }:

{
  # === Imports & User Identity ===
  imports = [
    ./packages.nix
  ];

  home.username = "arzon130";
  home.homeDirectory = "/home/arzon130";
  home.stateVersion = "26.05";

  programs.home-manager.enable = true;

  # === User Services ===
  services.kdeconnect.enable = true;

  # === X11 & GTK Pointer Cursor ===
  home.pointerCursor = {
    name = "Bibata-Modern-Classic";
    package = pkgs.bibata-cursors;
    size = 24;
    x11.enable = true;
    gtk.enable = true;
  };

  # === GTK & Qt Theming ===
  gtk = {
    enable = true;

    theme = {
      name = "Adwaita-dark";
      package = pkgs.gnome-themes-extra;
    };

    iconTheme = {
      name = "Papirus-Dark";
      package = pkgs.papirus-icon-theme;
    };

    cursorTheme = {
      name = "Bibata-Modern-Classic";
      package = pkgs.bibata-cursors;
      size = 24;
    };

    gtk2.extraConfig = ''
      gtk-application-prefer-dark-theme = true
    '';

    gtk3.extraConfig = {
      gtk-application-prefer-dark-theme = 1;
    };

    gtk4.extraConfig = {
      gtk-application-prefer-dark-theme = 1;
    };
  };

  qt = {
    enable = true;
    platformTheme.name = "gtk";
    style.name = "adwaita-dark";
  };

  # === GNOME / DConf Settings ===
  dconf.settings = {
    "org/gnome/desktop/interface" = {
      color-scheme = "prefer-dark";
      gtk-theme = "Adwaita-dark";
      icon-theme = "Papirus-Dark";
      cursor-theme = "Bibata-Modern-Classic";
      cursor-size = 24;
    };
  };

  # === Dotfiles (Out-of-Store Symlinks) ===
  # Link directly to the repository so dotfile edits apply live without rebuilding
  home.file = {
    ".config/alacritty".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/alacritty";

    ".config/bspwm".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/bspwm";

    ".config/dunst".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/dunst";

    ".config/fastfetch".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/fastfetch";

    ".config/hypr".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/hypr";

    ".config/picom".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/picom";

    ".config/eww".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/eww";

    ".config/eww-wayland".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/eww-wayland";

    ".config/polybar".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/polybar";

    ".config/rofi".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/rofi";

    ".config/sxhkd".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/sxhkd";

    ".config/wal".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/wal";

    ".config/waybar".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/waybar";

    ".local/share/nautilus/scripts/Send to Phone (KDE Connect)".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/nautilus/Send to Phone (KDE Connect)";
  };
}
