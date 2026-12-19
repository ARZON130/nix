# Regras Fixas do Setup (`arzon130`)

Este documento define as regras obrigatórias e convenções fixas deste repositório NixOS. Siga todas rigorosamente ao propor ou aplicar alterações.

## Sistema e Rebuild
- **Flake NixOS 26.05**: o rebuild do sistema deve ser feito **sempre** via:
  ```bash
  sudo nixos-rebuild switch --flake ~/arzon130#arzon130
  ```

## Ambiente Gráfico e Identidade (`arzon`)
- **Stack**: X11 + `bspwm` + `Picom v13` + `PolybarFull` + `Eww`.
- **Polybar**: configuração em `modules/home/dots/polybar/main/`.
- **Eww**: configuração em `modules/home/dots/eww/`.
- **Prefixo de janelas e estado**: usar sempre o prefixo **`arzon`** (`arzon-audio`, `arzon-media`, `arzon-cal`, `arzon-sys`, `arzon-notif`, `arzon-screenshot`, `arzon-themes`, `arzon-control`, `arzon-power`, `arzon-settings`), regras Picom `Eww - arzon-`, cache de capas em `/tmp/arzon-eww-art` e estado/overrides persistentes em `~/.local/state/arzon/` (`settings.json`, `theme.scss`, `rofi-colors.rasi`, `polybar-override.ini`, `picom-override.conf`, `dunst-theme.conf`, `bar-colors.env`) para não sujar o git.
- **Central de Configurações e Controle**: `arzon-settings` (barra lateral expansível: `Bar & Islands`, `Appearance & Theme`, `Clock & Media`, `Hardware & Huion`) aberta via `super + {apostrophe,dead_acute}` (`Super + ´` ou `Super + '`) no `sxhkdrc` ou pelo ícone de engrenagem no `arzon-control` (unificado em subpáginas `Início`, `Bluetooth`, `Huion/Tela`), gerenciada por `modules/home/dots/eww/scripts/settings-ctl.sh` e `wallpaper-colors.sh`.

## Monitores
- **`DP-2`**: `1920x1080 @ 180Hz` (`primary`).
- **`HDMI-1`**: Huion Kamvas 13 posicionada à direita da `DP-2`.
- **Autorandr**: perfil `dual` gerencia o layout dos dois monitores.

## Eww (`eww.scss`, `theme.scss`, IPC e Popups)
- Os arquivos `eww.scss` e `~/.local/state/arzon/theme.scss` devem ser **100% ASCII** (sem acentos ou caracteres não-ASCII, inclusive dentro de comentários `/* ... */` ou `// ...`).
  - **Motivo**: caracteres não-ASCII fazem o compilador SCSS injetar `@charset "UTF-8";` no CSS gerado, o que quebra o parser GTK3 do Eww.
- **Nunca** usar `pkill -x eww` no NixOS: o nome real do processo (`comm`) é `.eww-wrapped`. Usar sempre:
  ```bash
  timeout 2 eww -c "$HOME/.config/eww" kill
  pkill -x ".eww-wrapped"
  pkill -f "[e]ww -c"
  ```
- **Nunca** usar janela fullscreen invisível (`arzon-closer`) nem grab temporário de `Esc` no X11: ao clicar rápido, eles ficam presos no X11 e travam cliques no monitor `DP-2`.
- Fechar popups do Eww sempre por 3 meios seguros: (a) clicar novamente no mesmo ícone da Polybar ou repetir o atalho, (b) botão `×` no topo de cada popup, ou (c) atalho `super + Escape` (`popup-toggle.sh close`).
- Todas as chamadas de IPC do `eww` em scripts devem usar `timeout 2`, e processos em background devem fechar explicitamente os descritores de lock (`8>&- 9>&-`).

## Reinício da Polybar no NixOS
- Para reiniciar a Polybar, usar **sempre**:
  ```bash
  polybar-msg cmd quit
  pkill -f "/bin/polybar "
  ```
- **Nunca** usar apenas `pkill -x polybar` (no NixOS o processo/wrapper não é encerrado de forma confiável apenas com `pkill -x`).

## Bloqueio de Tela
- Usar **`i3lock`** (PAM já habilitado em `hosts/arzon130/configuration.nix` via `security.pam.services.i3lock.enable = true`).
- **Nunca** usar `xscreensaver`.
