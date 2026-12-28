# Configuração principal do Home Manager para o usuário `arzon130`.
# Orquestra Zsh, Starship, mpv+MPRIS, temas GTK/Qt, symlinks mutáveis (`mkOutOfStoreSymlink`)
# para `modules/home/dots/` e seed inicial de estado em `~/.local/state/arzon/`.
{ config, lib, pkgs, ... }:

{
  # === Imports & User Identity ===
  imports = [
    ./packages.nix
    ./quickshell.nix
    ./hypr-plugins.nix
  ];

  home.username = "arzon130";
  home.homeDirectory = "/home/arzon130";
  home.stateVersion = "26.05";

  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
  };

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

  # === Media Player (mpv + MPRIS for Quickshell MediaService) ===
  programs.mpv = {
    enable = true;
    scripts = [ pkgs.mpvScripts.mpris ];
  };

  # === GTK & Qt Theming ===
  # ~/.config/gtk-3.0/ and ~/.config/gtk-4.0/ (settings.ini & gtk.css) are intentionally
  # left unmanaged by Home Manager so apply-palette.sh can write them atomically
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
  xdg.configFile."nvim".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/nvim";

  home.file = {
    ".config/alacritty".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/alacritty";

    ".config/fastfetch".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/fastfetch";

    ".config/hypr".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/hypr";

    ".config/rofi".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/rofi";

    ".local/share/nautilus/scripts/Send to Phone (KDE Connect)".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/arzon130/modules/home/dots/nautilus/Send to Phone (KDE Connect)";
  };

  # === Clean-Bootstrap Runtime State Seed ===
  # Ensures Alacritty, Hyprlock, and Rofi never fail on missing runtime imports
  # before Quickshell's apply-palette.sh runs on a freshly installed system.
  home.activation.ensureArzonRuntimeState = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    cache_dir="''${XDG_CACHE_HOME:-$HOME/.cache}/arzon"
    state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/arzon"
    run mkdir -p "$cache_dir" "$state_dir"

    if [ ! -s "$state_dir/alacritty-theme.toml" ]; then
      run tee "$state_dir/alacritty-theme.toml" >/dev/null <<'EOF'
# Seed dark Material 3 palette (overwritten live by quickshell/scripts/apply-palette.sh)
[font]
normal = { family = "JetBrainsMono Nerd Font" }

[colors.primary]
background = "#12131c"
foreground = "#e2e1ef"

[colors.cursor]
text = "#14162b"
cursor = "#9fa8ff"

[colors.selection]
text = "#e2e1ef"
background = "#313347"

[colors.normal]
black = "#1d1e2b"
red = "#e2574c"
green = "#86cbd0"
yellow = "#9fa8ff"
blue = "#8aadd6"
magenta = "#9fa8ff"
cyan = "#86cbd0"
white = "#e2e1ef"
EOF
    fi

    if [ ! -s "$state_dir/hyprlock-colors.conf" ]; then
      run tee "$state_dir/hyprlock-colors.conf" >/dev/null <<'EOF'
# Seed dark Material 3 palette (overwritten live by quickshell/scripts/apply-palette.sh)
$arzon_bg = rgb(12131c)
$arzon_surface = rgba(29, 30, 43, 0.88)
$arzon_border = rgba(141, 143, 163, 0.28)
$arzon_fg = rgb(e2e1ef)
$arzon_muted = rgb(a8a7bc)
$arzon_accent = rgb(9fa8ff)
$arzon_blue = rgb(8aadd6)
$arzon_alert = rgb(e2574c)
$arzon_font = JetBrainsMono Nerd Font
$arzon_radius = 14
EOF
    fi

    if [ ! -s "$state_dir/rofi-colors.rasi" ]; then
      run tee "$state_dir/rofi-colors.rasi" >/dev/null <<'EOF'
/* Seed dark Material 3 palette (overwritten live by quickshell/scripts/apply-palette.sh) */
* {
    bg: rgba(18, 19, 28, 0.93);
    bg-input: rgba(29, 30, 43, 0.89);
    bg-card: rgba(38, 40, 56, 0.89);
    bg-selected: rgba(49, 51, 71, 0.95);
    border-col: rgba(141, 143, 163, 0.28);
    border-soft: rgba(141, 143, 163, 0.14);
    fg: #e2e1ef;
    muted: #a8a7bc;
    accent: #9fa8ff;
    accent-fg: #14162b;
    accent-tint: rgba(159, 168, 255, 0.18);
    blue: #8aadd6;
    cyan: #86cbd0;
    green: #86cbd0;
    purple: #9fa8ff;
    alert: #e2574c;

    arzon-radius: 14px;
    arzon-tile-radius: 12px;
    arzon-inner-radius: 10px;
    arzon-font: "JetBrainsMono Nerd Font 10";
    arzon-font-bold: "JetBrainsMono Nerd Font Bold 11";
    arzon-font-sm: "JetBrainsMono Nerd Font 9";
}
EOF
    fi
  '';
}
