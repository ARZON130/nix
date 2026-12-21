{ config, pkgs, ... }:

{
  home.packages = with pkgs; [
    # === Core CLI Utilities ===
    git
    gh
    curl
    libnotify
    wget
    unzip
    zip
    jq
    bc
    ripgrep
    fd
    eza
    bat
    procps

    # === Terminal, Editors & Desktop Apps ===
    nwg-look
    alacritty
    neovim
    yazi
    htop
    btop
    lm_sensors
    fastfetch
    vesktop
    xclip
    megacmd
    megasync

    # === Window Manager & Desktop Shell (X11 / bspwm) ===
    bspwm
    sxhkd
    polybarFull
    eww
    picom
    dunst
    rofi
    gtk3
    gobject-introspection
    (writeShellScriptBin "arzon-python-gtk3" ''
      export GI_TYPELIB_PATH="${lib.makeSearchPath "lib/girepository-1.0" [
        (lib.getLib gtk3)
        (lib.getLib glib)
        (lib.getLib pango)
        (lib.getLib gdk-pixbuf)
        (lib.getLib harfbuzz)
        (lib.getLib at-spi2-core)
        (lib.getLib gobject-introspection)
        (lib.getLib gobject-introspection-unwrapped)
      ]}''${GI_TYPELIB_PATH:+:$GI_TYPELIB_PATH}"
      exec "${python3.withPackages (ps: [ ps.pygobject3 ])}/bin/python3" "$@"
    '')

    # === Wayland / Hyprland ===
    wl-clipboard
    cliphist
    grim
    slurp
    satty
    waybar
    awww # Renamed from swww in nixpkgs-26.05 (provides awww & awww-daemon)
    hyprpicker
    hyprlock
    hyprsunset
    hypridle

    # === Media & Thumbnails ===
    yt-dlp
    ffmpeg

    # === X11 & Display Management ===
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

    # === Wallpaper & Screen Lock ===
    nitrogen
    feh
    i3lock

    # === Audio & Media ===
    playerctl
    pulseaudio
    pamixer
    pavucontrol
    wireplumber

    # === Network, Bluetooth & Hardware ===
    networkmanagerapplet
    blueman
    brightnessctl
    ddcutil
    zenity

    # === Screenshots, Themes & Fonts ===
    maim
    slop
    xcolor
    xdotool
    gnome-themes-extra
    papirus-icon-theme
    bibata-cursors
    catppuccin-cursors.mochaDark
    nerd-fonts.jetbrains-mono
    nerd-fonts.terminess-ttf
    font-awesome
  ];
}
