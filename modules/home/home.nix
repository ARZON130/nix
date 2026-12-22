{ config, pkgs, ... }:

{
  # === Imports & User Identity ===
  imports = [
    ./packages.nix
    ./x11-legacy.nix
    ./quickshell.nix
  ];

  home.username = "arzon130";
  home.homeDirectory = "/home/arzon130";
  home.stateVersion = "26.05";

  programs.home-manager.enable = true;

  # === User Services ===
  services.kdeconnect.enable = true;

  # === Interactive Shell (Zsh + Autosuggestions + Syntax Highlighting) ===
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    history = {
      size = 10000;
      save = 10000;
      ignoreDups = true;
      ignoreAllDups = true;
      share = true;
    };

    shellAliases = {
      ls = "eza --icons";
      ll = "eza -la --icons";
      lt = "eza --tree --level=2 --icons";
      cat = "bat --paging=never";
      rebuild = "nh os switch -H arzon130";
      nbuild = "nh os test -H arzon130";
    };

    initContent = ''
      # Muted gray inline autosuggestions (accept with Right Arrow)
      ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=8'

      # Standard terminal navigation & editing keybindings (Alacritty / xterm)
      bindkey -e
      bindkey '^[[H' beginning-of-line
      bindkey '^[OH' beginning-of-line
      bindkey '^[[1~' beginning-of-line
      bindkey '^[[F' end-of-line
      bindkey '^[OF' end-of-line
      bindkey '^[[4~' end-of-line
      bindkey '^[[3~' delete-char
      bindkey '^[[1;5D' backward-word
      bindkey '^[[1;5C' forward-word

      # Prefix-based history search on Up/Down arrows
      autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
      zle -N up-line-or-beginning-search
      zle -N down-line-or-beginning-search
      bindkey '^[[A' up-line-or-beginning-search
      bindkey '^[OA' up-line-or-beginning-search
      bindkey '^[[B' down-line-or-beginning-search
      bindkey '^[OB' down-line-or-beginning-search
    '';
  };

  # === Prompt (Starship) ===
  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    settings = {
      add_newline = false;
      format = "$directory$git_branch$git_status$cmd_duration$character";

      directory = {
        style = "bold cyan";
        truncation_length = 3;
        truncation_symbol = "…/";
        read_only = " 󰌾";
      };

      git_branch = {
        symbol = " ";
        style = "bold purple";
        format = "on [$symbol$branch]($style) ";
      };

      git_status = {
        style = "bold yellow";
        format = "([$all_status$ahead_behind]($style) )";
      };

      cmd_duration = {
        min_time = 2000;
        style = "bold yellow";
        format = "took [$duration]($style) ";
      };

      character = {
        success_symbol = "[❯](bold green)";
        error_symbol = "[❯](bold red)";
      };
    };
  };

  # === Media Player (mpv + MPRIS for Waybar & arzon-media) ===
  programs.mpv = {
    enable = true;
    scripts = [ pkgs.mpvScripts.mpris ];
  };

  # === GTK & Qt Theming ===
  # ~/.config/gtk-3.0/ and ~/.config/gtk-4.0/ (settings.ini & gtk.css) are intentionally
  # left unmanaged by Home Manager so Hub (settings-ctl.sh) can write them atomically
  # for live theme/cursor/font reload via the patched gtk-overlay.
  qt = {
    enable = true;
    platformTheme.name = "gtk";
    style.name = "adwaita-dark";
  };

  # === GNOME / DConf Settings ===
  dconf.settings = {
    "org/gnome/desktop/interface" = {
      color-scheme = "prefer-dark";
      gtk-theme = "adw-gtk3-dark";
      icon-theme = "Papirus-Dark";
    };
  };

  # === Dotfiles (Out-of-Store Symlinks) ===
  # Link directly to the repository so dotfile edits apply live without rebuilding.
  # Note: .config/eww stays always active because eww-wayland imports ../eww/eww.scss
  # and calls shared scripts in ~/.config/eww/scripts/.
  home.file = {
    ".config/alacritty".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/alacritty";

    ".config/dunst".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/dunst";

    ".config/fastfetch".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/fastfetch";

    ".config/hypr".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/hypr";

    ".config/eww".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/eww";

    ".config/eww-wayland".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/eww-wayland";

    ".config/rofi".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/rofi";

    ".config/wal".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/wal";

    ".config/waybar".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/waybar";

    ".local/share/nautilus/scripts/Send to Phone (KDE Connect)".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/nautilus/Send to Phone (KDE Connect)";
  };
}
