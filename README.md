# arzon130 — NixOS + Hyprland + Quickshell + Neovim 0.12

Configuração pessoal e declarativa de **NixOS 26.05 (Flakes)** + **Home Manager** para um ambiente desktop Wayland focado em baixa latência (180Hz), estética **Material 3 Expressive** com tema dinâmico ao vivo e **0% de CPU em idle**.

> **Nota sobre idioma:** a interface gráfica (Quickshell e Neovim) é mantida em inglês por consistência visual; a documentação e organização do repositório estão em português.

<!--
## Screenshots

Adicione capturas reais em `docs/screenshots/` e descomente os blocos abaixo quando quiser exibi-las:

![Desktop e Barra Quickshell](docs/screenshots/desktop.png)
![Control Center e My Music](docs/screenshots/panels.png)
![Neovim Material 3](docs/screenshots/neovim.png)
-->

---

## Stack Real

| Camada | Ferramentas configuradas |
| --- | --- |
| **Sistema & Build** | NixOS `26.05` (Flakes), Home Manager `26.05`, [`nh`](hosts/arzon130/configuration.nix), kernel CachyOS (`linuxPackages-cachyos-latest-lto-x86_64-v3`) |
| **Compositor Wayland** | Hyprland (Direct Scanout, VRR=2, tearing seletivo para jogos, plugin declarativo `Hyprspace`) |
| **Desktop Shell** | **Quickshell** (Qt 6.11.3, 90 arquivos QML): barra, Control Center, mixer PipeWire, player + `My Music`, notificações, Settings Hub, launcher/dock, Lock Screen PAM + IdleMonitor, captura congelada com pins e desktop widgets |
| **Tema Dinâmico** | [`apply-palette.sh`](modules/home/dots/quickshell/scripts/apply-palette.sh) (`matugen` + 7 presets fixos) + live-reload GTK3/GTK4 ([`gtk-overlay.nix`](modules/nixos/gtk-overlay.nix)) + ícones de pasta dinâmicos no Nautilus ([`gen-folder-icons.py`](modules/home/dots/quickshell/scripts/gen-folder-icons.py)) |
| **Editor** | **Neovim 0.12** modular em Lua (`vim.lsp.config` nativo, sem `mason.nvim`, `lazy.nvim`, `snacks.nvim`, `blink.cmp`, `oil.nvim`, `conform.nvim`, `nvim-treesitter`) |
| **Terminal & Shell** | Alacritty, Zsh (autosuggestions + syntax highlighting), Starship, `eza`, `bat`, `ripgrep`, `fd`, `yazi` |
| **Captura & Gravação** | `grim`, `slurp`, `satty`, `tesseract` (OCR `eng`/`por`), `zbar` (QR), `gpu-screen-recorder` (AMD VA-API 60fps), `cliphist` + `wl-clipboard` |
| **Launcher & Info** | Rofi (fallback do launcher, com 5 skins em [`modules/home/dots/rofi/skins/`](modules/home/dots/rofi/skins)), Fastfetch |
| **Mídia & Rede** | `mpv` + MPRIS, `yt-dlp`, `playerctl`, `cava`, PipeWire, KDE Connect, Tailscale/Taildrop |

---

## Destaques Técnicos

- **Arquitetura Híbrida NixOS:** binários, LSPs, formatadores, plugins Hyprland e runtime Qt6 são declarados em [`modules/home/packages.nix`](modules/home/packages.nix), [`modules/home/quickshell.nix`](modules/home/quickshell.nix) e [`modules/home/hypr-plugins.nix`](modules/home/hypr-plugins.nix). Já as configurações em [`modules/home/dots/`](modules/home/dots) são ligadas via `config.lib.file.mkOutOfStoreSymlink` em [`modules/home/home.nix`](modules/home/home.nix), permitindo editar e recarregar ao vivo sem rebuild.
- **Paleta Material 3 Ao Vivo em Todo o Desktop:** [`apply-palette.sh`](modules/home/dots/quickshell/scripts/apply-palette.sh) extrai tokens do wallpaper ativo via `matugen` (ou aplica um dos 7 esquemas fixos: *Tokyo Night*, *Catppuccin Mocha*, *Kanagawa*, *Rosé Pine*, *Gruvbox Dark*, *Nord*, *OLED Mono*) e sincroniza atomicamente Quickshell, GTK3/GTK4 (via patches em [`modules/nixos/patches/`](modules/nixos/patches)), pastas do Nautilus, Hyprland/Hyprspace, Hyprlock, Alacritty, Rofi, Neovim, Vesktop e terminais abertos via OSC.
- **Quickshell 180Hz / 0% CPU em Idle + `My Music`:** painéis e overlays sob demanda montados via `LazyLoader`, camadas click-through com `mask: Region {}`, timers/Cava pausados automaticamente em fullscreen, Game Mode e Lock Screen, além do módulo `My Music` ([`media-ctl.sh`](modules/home/dots/quickshell/scripts/media-ctl.sh) + [`mpv-guard.lua`](modules/home/dots/quickshell/scripts/mpv-guard.lua)) com busca/sync YouTube Music, playlists `.m3u` e retry HLS in-place.
- **Neovim 0.12 Nativo (~20 ms de startup):** bytecode cache (`vim.loader.enable()`), LSPs nativos via `vim.lsp.config`/`vim.lsp.enable` (`nixd`, `qmlls`, `lua-language-server`, `basedpyright`, `ruff`, `vtsls`, `clangd`, `bash-language-server`) condicionados a `vim.fn.executable`, `blink.cmp` pure-Lua lazy em `InsertEnter` e recarga de cores via `vim.uv.new_fs_event` (zero polling).
- **Dual Monitor + Huion Kamvas 13:** configurado para monitor principal `DP-2` (`1920x1080@179.96Hz`) + mesa digitalizadora `HDMI-A-1` (`1920x1080@60Hz`), com [`huion-ctl.sh`](modules/home/dots/quickshell/scripts/huion-ctl.sh) controlando modos de display (*extend*, *mirror*, *huion-only*), Drawing Mode, rotação `0°/180°` e alternância de saída da caneta.
- **Automação Interna em `.agents/`:** regras e skills reutilizáveis para adicionar módulos, sincronizar temas Material 3, auditar bootstrap limpo e rodar a bateria de validação antes de commits.

---

## Estrutura do Repositório

```text
.
├── flake.nix                          # Inputs (nixpkgs 26.05, unstable, home-manager, nix-cachyos-kernel) e outputs
├── flake.lock                         # Revisões pinadas da flake
├── hosts/
│   └── arzon130/
│       ├── configuration.nix          # Sistema NixOS (kernel, boot, PipeWire, Hyprland, Steam/Gamescope, SSH, nh)
│       └── hardware-configuration.nix # Partições e módulos de kernel gerados para a máquina atual
├── modules/
│   ├── nixos/                         # Módulos de sistema importados por configuration.nix
│   │   ├── gtk-overlay.nix            # Live-reload de gtk.css (GTK3/GTK4) via replaceDependencies
│   │   ├── patches/                   # Patches de GFileMonitor para GTK3 e GTK4
│   │   ├── performance.nix            # zram zstd, AMD Navi 33, GameMode, PipeWire sem xruns, sysctl BBR/VM, oomd
│   │   └── tailscale.nix              # Tailscale peer-to-peer (Taildrop) sem alterar rotas de gaming
│   └── home/                          # Camada Home Manager do usuário
│       ├── home.nix                   # Zsh, Starship, mpv, GTK/Qt, symlinks mutáveis e seed inicial de estado
│       ├── packages.nix               # CLI, apps, LSPs, formatadores, runtime Wayland, fontes e temas
│       ├── quickshell.nix             # Wrapper Qt6 do Quickshell + symlink ~/.config/quickshell + matugen/cava
│       ├── hypr-plugins.nix           # Gera ~/.config/arzon/hypr-plugins.conf (Hyprspace com ABI casada)
│       └── dots/                      # Dotfiles mutáveis (veja modules/home/dots/README.md)
│           ├── alacritty/             # Terminal (importa tema dinâmico em ~/.local/state/arzon/)
│           ├── fastfetch/             # Resumo de sistema no terminal
│           ├── hypr/                  # hyprland.conf, hyprlock.conf e scripts de janela/IPC
│           ├── nautilus/              # Ação de menu "Send to Phone (KDE Connect)"
│           ├── nvim/                  # Neovim 0.12 modular (veja modules/home/dots/nvim/README.md)
│           ├── quickshell/            # Shell completo em QML + scripts (veja modules/home/dots/quickshell/README.md)
│           └── rofi/                  # Fallback de launcher + 5 skins RASI
└── .agents/                           # Regras e workflows de manutenção assistida
    ├── rules/                         # arzon-core.md, quickshell-qml.md, neovim-nix.md
    └── skills/                        # add-modulo, check-bootstrap, sync-tema, validar-setup
```

Documentação por subpasta:
- [`modules/home/dots/README.md`](modules/home/dots/README.md) — visão rápida de todos os dotfiles mutáveis e arquivos de estado em runtime.
- [`modules/home/dots/quickshell/README.md`](modules/home/dots/quickshell/README.md) — arquitetura dos serviços, painéis, scripts e validação `qs-lint.sh`.
- [`modules/home/dots/nvim/README.md`](modules/home/dots/nvim/README.md) — módulos Lua, plugins, LSPs Nix e recarga de tema.

---

## Atalhos Essenciais

### Hyprland & Quickshell ([`hyprland.conf`](modules/home/dots/hypr/hyprland.conf))

| Atalho | Ação |
| --- | --- |
| `Super + Return` / `Super + Alt + Return` | Abre Alacritty herdando CWD ativo / novo Alacritty no `$HOME` |
| `Super + Shift + Return` | Alterna terminal scratchpad flutuante (`special:term`) |
| `Super + Space` | Abre Launcher Quickshell (fallback Rofi) |
| `Super + Shift + V` | Histórico de clipboard (`cliphist`) |
| `Super + W` | Seletor visual de wallpapers (Quickshell) |
| `Super + '` ou `Super + ´` | Arzon Settings Hub (layout ABNT2 `code:49` / `code:34`) |
| `Super + Shift + '` ou `´` | Control Center (`Super + B` abre direto em Bluetooth) |
| `Super + Alt + T` | Seletor de temas (Settings Hub → Appearance) |
| `Super + /` | Keybinds Cheat Sheet |
| `Super + Alt + C` | Color Picker (`hyprpicker`) |
| `Super + S` / `Super + Ctrl + Shift + L` | Menu de energia / Lock Screen nativo Quickshell |
| `Super + Escape` | Fecha qualquer popup aberto do Quickshell |
| `Super + Shift + Tab` / `Super + Alt + Tab` | Workspace Overview / Hyprspace |
| `Super + Alt + E` | Modo de edição dos Desktop Widgets |
| `Super + Q` / `Super + Shift + Q` | Fecha janela ativa / força encerramento |
| `Super + H / J / K / L` | Move foco (com `Shift`: troca posição da janela) |
| `Super + F` / `Super + M` / `Super + V` / `Super + T` | Fullscreen / Maximizar / Floating / Tiled |
| `Super + Shift + O` | Pop-out da janela ativa (float + pin + centralizada) |
| `Super + BackSpace` / `Super + Shift + BackSpace` | Alterna transparência (82% ↔ 100%) / força opaco |
| `Super + Shift + Space` | Cicla layout do workspace (`dwindle → master → scrolling → monocle`) |
| `Super + 1..0` / `Super + Shift + 1..0` | Troca de workspace / move janela (com `Ctrl + Shift`: silencioso) |
| `Super + Alt + 1..9` | Abre ou foca app fixado no slot `1..9` do Dock |
| `Super + Shift + D` | Alterna saída da caneta Huion (`HDMI-A-1` ↔ `DP-2`) |
| `Print` ou `Super + Shift + A` | Captura de área congelada (`ShotOverlay`) |
| `Super + Print` / `Super + Shift + Print` / `Ctrl + Print` | Captura da tela ativa / delay 3s / todos os monitores |
| `Super + Alt + A` / `Super + Shift + W` / `Super + Alt + S` | Janela ativa / selecionar janela / anotar no Satty |
| `Super + Ctrl + T` / `Shift + T` / `Alt + T` | Reference Pins: modo tracing / ocultar / fechar todos |
| `Super + Shift + R` | Inicia/para gravação de tela (`gpu-screen-recorder`) |
| `Super + Shift + P` / `Super + Ctrl + P` | Enviar arquivo ao celular / painel KDE Connect |
| `Super + Alt + O` | Cicla saída de áudio ativa |
| `Super + Alt + P` | Alterna submap `passthrough` (encaminha teclas para VMs) |
| `Super + Shift + Escape` / `Super + Ctrl + Shift + E` | `hyprctl reload` / reinicia Quickshell |

### Neovim ([`keymaps.lua`](modules/home/dots/nvim/lua/arzon/keymaps.lua), [`lsp.lua`](modules/home/dots/nvim/lua/arzon/lsp.lua), [`snacks.lua`](modules/home/dots/nvim/lua/plugins/snacks.lua), [`editor.lua`](modules/home/dots/nvim/lua/plugins/editor.lua))

Leader configurado em `Space`:

| Atalho | Ação |
| --- | --- |
| `<leader>ff` / `<leader>fg` / `<leader>fb` / `<leader>fr` | Snacks Picker: arquivos, live grep, buffers e recentes |
| `<leader>fp` / `<leader>fk` / `<leader>fd` / `<leader>fD` | Projetos, keymaps, diagnósticos do workspace / buffer |
| `-` / `<leader>e` | Oil.nvim (diretório pai / janela flutuante) |
| `s` / `S` | Flash jump / Flash Treesitter |
| `<C-h/j/k/l>` / `<S-h>` / `<S-l>` | Navegar splits e buffers (`<leader>bd` fecha mantendo layout) |
| `<C-\>` ou `<leader>tt` | Alterna terminal flutuante (Snacks) |
| `gd` / `gD` / `gi` / `K` / `<leader>lr` / `grr` | Definição, declaração, implementações, hover, referências (Snacks / nativo) |
| `<leader>ca` / `<leader>cr` / `<leader>cd` / `<leader>cf` | Code action, rename, diagnósticos da linha, formatar (`conform.nvim`) |
| `[d` / `]d` e `[h` / `]h` | Próximo/anterior diagnóstico e hunk Git (`gitsigns.nvim`) |
| `<leader>gp` / `<leader>gs` / `<leader>gr` / `<leader>gb` | Preview, stage, reset e blame do hunk Git |
| `<leader>uf` / `<leader>ut` / `<leader>uh` | Toggle format-on-save, recarregar tema Material 3, toggle inlay hints |
| `<leader>l` | Abrir gerenciador `lazy.nvim` |

---

## Como Usar e Adaptar para Outra Máquina

### 1. Aplicar o sistema e o Home Manager

```bash
# Rebuild completo do NixOS + Home Manager
nh os switch ~/arzon130 -H arzon130

# Ou sem nh:
sudo nixos-rebuild switch --flake ~/arzon130#arzon130

# Apenas alterações de usuário (Home Manager standalone)
nh home switch ~/arzon130
```

Edições dentro de `modules/home/dots/` aplicam ao vivo (sem rebuild) graças aos symlinks mutáveis:

```bash
hyprctl reload                            # Recarrega regras/atalhos do Hyprland
~/.config/hypr/scripts/shell-ipc.sh reload # Reinicia o Quickshell
```

### 2. Pontos obrigatórios para adaptar a outro hardware/usuário

1. **Hardware e partições:** substitua [`hosts/arzon130/hardware-configuration.nix`](hosts/arzon130/hardware-configuration.nix) pelo arquivo gerado com `nixos-generate-config` na máquina de destino.
2. **Usuário e caminhos:** troque `arzon130` em [`flake.nix`](flake.nix), [`hosts/arzon130/configuration.nix`](hosts/arzon130/configuration.nix), [`modules/home/home.nix`](modules/home/home.nix), [`modules/nixos/tailscale.nix`](modules/nixos/tailscale.nix) e o `XCURSOR_PATH` em [`modules/home/dots/hypr/hyprland.conf`](modules/home/dots/hypr/hyprland.conf#L23).
3. **Kernel e GPU:** em [`hosts/arzon130/configuration.nix`](hosts/arzon130/configuration.nix) o kernel usa `linuxPackages-cachyos-latest-lto-x86_64-v3` (Zen 3) e [`modules/nixos/performance.nix`](modules/nixos/performance.nix) habilita `hardware.amdgpu.initrd.enable = true` (AMD Navi 33). Ajuste conforme sua CPU/GPU.
4. **Monitores e Huion Kamvas 13:** atualize as linhas `monitor = ...` e o bloco `tablet` / `device` em [`modules/home/dots/hypr/hyprland.conf`](modules/home/dots/hypr/hyprland.conf), além das constantes `DP_SPEC`/`HDMI_*` em [`modules/home/dots/quickshell/scripts/huion-ctl.sh`](modules/home/dots/quickshell/scripts/huion-ctl.sh).
5. **Segurança SSH (opcional):** em [`hosts/arzon130/configuration.nix`](hosts/arzon130/configuration.nix#L98-L101), `services.openssh.settings.PasswordAuthentication` está `true`; para uso exposto em rede, prefira chaves SSH (`false`).
