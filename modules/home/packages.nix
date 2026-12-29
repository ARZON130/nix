# Pacotes declarativos de usuário (Home Manager): utilitários CLI, apps desktop,
# LSPs/formatadores/Tree-sitter para o Neovim 0.12, runtime Wayland/Hyprland,
# wrapper `arzon-python-gtk3`, áudio, captura de tela, fontes e temas.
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
    deadlock-mod-manager
    megacmd
    megasync
    (pkgs.writeShellScriptBin "antigravity" ''
      exec env NIXPKGS_ALLOW_UNFREE=1 nix --extra-experimental-features "nix-command flakes" run --impure github:numtide/llm-agents.nix#antigravity-cli -- "$@"
    '')

    # === Neovim LSPs, Formatters & Tree-sitter ===
    tree-sitter
    gcc
    nixd
    nixfmt
    qt6.qtdeclarative # Provides qmlls, qmllint & qmlformat for Quickshell QML
    lua-language-server
    stylua
    basedpyright
    ruff
    vtsls
    clang-tools # Provides clangd & clang-format
    bash-language-server
    shfmt

    # === Desktop Shell & GTK Runtime ===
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
    (tesseract.override { enableLanguages = [ "eng" "por" ]; })
    zbar
    awww # Renamed from swww in nixpkgs-26.05 (provides awww & awww-daemon)
    hyprpicker
    hyprlock
    hyprsunset

    # === Media & Thumbnails ===
    yt-dlp
    ffmpeg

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

    # === Themes, Cursors & Fonts ===
    adw-gtk3
    gnome-themes-extra
    papirus-icon-theme
    bibata-cursors
    catppuccin-cursors.mochaDark
    nerd-fonts.jetbrains-mono
    font-awesome
  ];
}
