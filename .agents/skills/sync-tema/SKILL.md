---
name: sync-tema
description: >-
  Workflow /sync-tema para conectar qualquer app novo ou já instalado à paleta
  Material 3 ao vivo via apply-palette.sh com escrita atômica, recarga sem polling
  em idle e fallback dark seguro.
---

# Workflow `/sync-tema` — Sincronizar App com a Paleta Material 3

**Entrada:** nome do aplicativo a integrar ao motor de paleta (ex.: `yazi`, `btop`, `tmux`, `zathura`, `dunst`, etc.).

## Passos Obrigatórios

### 1. Inspecionar o Motor de Paleta e o App
1. Localize com `grep -n` os blocos de saída e variáveis de cor em `~/arzon130/modules/home/dots/quickshell/scripts/apply-palette.sh`:
   - Tokens já extraídos para `Wallpaper Dynamic` (`matugen`) e `Fixed Scheme`: `BG_HEX`, `SURF_HEX`, `SURF_HIGH_HEX`, `SURF_HOV_HEX`, `FG_HEX`, `MUTED_HEX`, `ACCENT_HEX`, `ACCENT_FG`, `BLUE_HEX`, `CYAN_HEX`, `ALERT_HEX`, `ALERT_FG`, `BORDER_HEX` (e versões `*_RGB`).
2. Verifique como o app alvo carrega temas (arquivo importado, include, symlink ou script) em `modules/home/dots/<app>/` (ou crie a config se necessário).

### 2. Escrita Atômica Sem Sujar o Repositório
- Adicione um passo dedicado em `modules/home/dots/quickshell/scripts/apply-palette.sh` usando a função existente `write_file_atomic` (`mktemp` + `mv -f`).
- Grave o arquivo gerado em `~/.cache/arzon/<app>-theme.<ext>` (ou `~/.local/state/arzon/`), nunca sobrescrevendo arquivos rastreados pelo Git.
- Garanta funcionamento idêntico nos dois modos: **Wallpaper Dynamic** e **Fixed Scheme** (`--preset`), sem alterar nem quebrar os consumidores atuais (GTK3/4, Hyprlock, Alacritty, Rofi, Hyprland, Vesktop, Neovim e OSC).

### 3. Recarga ao Vivo com 0% CPU em Idle
- Configure o mecanismo mais leve suportado pelo app:
  - watcher nativo de diretório/inotify (como `vim.uv.new_fs_event` no Neovim, sempre observando o diretório para suportar rename atômico `mv -f`); ou
  - sinal/IPC disparado uma única vez no `apply-palette.sh` (`pkill -USR1`, socket IPC com `timeout 1`, etc.), protegido com `|| true` para nunca falhar se o app não estiver aberto.
- **Proibido:** loops de polling em background ou timers periódicos consumindo CPU em idle.

### 4. Fallback Dark Seguro em Boot Limpo
- Garanta que a configuração do app em `modules/home/dots/<app>/` carregue um fallback dark legível (ou ignore o include ausente sem erro) caso `~/.cache/arzon/<app>-theme.<ext>` ainda não exista antes da primeira execução do `apply-palette.sh`.

### 5. Gate de Validação & Loop de Correção Automática
1. Valide sintaxe do script:
   ```bash
   bash -n ~/arzon130/modules/home/dots/quickshell/scripts/apply-palette.sh
   ```
2. Teste geração segura a partir do `matugen.json` ativo (sem alterar wallpaper nem ícones de pasta):
   ```bash
   ~/arzon130/modules/home/dots/quickshell/scripts/apply-palette.sh --json --no-folders
   ```
3. Valide o arquivo gerado em `~/.cache/arzon/` (sintaxe do formato alvo + ausência de tokens vazios) e teste `apply-palette.sh --dry-run`.
4. Se qualquer validação falhar, corrija e repita o gate até **exit code 0**.

### 6. Entrega Final
Informe o caminho do arquivo de tema gerado, o mapeamento de tokens Material 3 aplicado, como a recarga ao vivo funciona e o comando rápido para testar trocando o wallpaper/preset.
