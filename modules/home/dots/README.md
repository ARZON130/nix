# Dotfiles Mutáveis (`modules/home/dots/`)

Todas as subpastas deste diretório são linkadas diretamente no `$HOME` via `config.lib.file.mkOutOfStoreSymlink` em [`modules/home/home.nix`](../home.nix) e [`modules/home/quickshell.nix`](../quickshell.nix). Isso permite editar configurações ao vivo sem precisar rodar rebuild do NixOS/Home Manager.

## Mapa das Subpastas

| Pasta | Destino no `$HOME` | Papel |
| --- | --- | --- |
| [`alacritty/`](alacritty/alacritty.toml) | `~/.config/alacritty` | Emulador de terminal; importa cores e fonte dinâmicas de `~/.local/state/arzon/alacritty-theme.toml` |
| [`fastfetch/`](fastfetch/config.jsonc) | `~/.config/fastfetch` | Layout minimalista de informações do sistema |
| [`hypr/`](hypr/hyprland.conf) | `~/.config/hypr` | `hyprland.conf`, `hyprlock.conf` e scripts auxiliares (`cwd-launch.sh`, `dock-launch.sh`, `launch-or-focus.sh`, `scratchpad-term.sh`, `shell-ipc.sh`, `window-opacity-toggle.sh`, `window-pop.sh`, `workspace-layout-cycle.sh`) |
| [`nautilus/`](nautilus/) | `~/.local/share/nautilus/scripts/Send to Phone (KDE Connect)` | Script de menu de contexto do Nautilus para enviar arquivos via KDE Connect / Taildrop |
| [`nvim/`](nvim/README.md) | `~/.config/nvim` | Configuração modular do Neovim 0.12 puro em Lua |
| [`quickshell/`](quickshell/README.md) | `~/.config/quickshell` | Desktop shell completo em QML (Qt 6.11.3) + motor de paleta e scripts de controle |
| [`rofi/`](rofi/config.rasi) | `~/.config/rofi` | Launcher fallback (`launcher.rasi`) + 5 skins em `skins/` (`card`, `compact`, `grid`, `sidebar`, `spotlight`) |

## Estado em Runtime (Fora do Git)

Nenhum script altera arquivos rastreados dentro de `modules/home/dots/`. Caches e estados mutáveis ficam isolados em:
- `~/.cache/arzon/` — `matugen.json`, `nvim-palette.lua`, miniaturas de wallpaper (`wp-thumbs/`) e capas de música (`music-thumbs/`, `art/`).
- `~/.local/state/arzon/` — `qs-prefs.json`, `alacritty-theme.toml`, `hyprlock-colors.conf`, `rofi-colors.rasi`, `rec-state`, biblioteca/playlists do `My Music` e preferências de hardware.
