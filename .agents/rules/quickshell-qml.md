---
trigger: glob
globs: modules/home/dots/quickshell/**
description: Regras estritas para Quickshell (Qt 6.11.3, qs-lint.sh, 180Hz/0% idle CPU, Prefs.qml e My Music).
---

# Regras Quickshell QML (`modules/home/dots/quickshell/`)

## Qt 6.11.3 — Tipagem Inteira Estrita
- Todo `font.pixelSize`, `sourceSize.width`, `sourceSize.height`, dimensões inteiras e propriedades `int` devem ser **inteiros estritos**.
- Envolva qualquer divisão ou escala com `Math.round(...)` — nunca atribua literais ou expressões float a `font.pixelSize` ou `sourceSize`.

## Higiene Obrigatória do `qs-lint.sh`
- **NUNCA** usar (nem dentro de comentários `//` ou `/* */`) em arquivos `.qml`:
  - `Hyprland.toplevels`, `activeToplevel` ou `refreshToplevels`
  - `dispatch("keyword ..."`
  - `SpringAnimation`
  - `Qt5Compat.GraphicalEffects`
  - `gc()` manual
- Após **qualquer** alteração em `.qml`, rodar obrigatoriamente:
  ```bash
  ~/arzon130/modules/home/dots/quickshell/scripts/qs-lint.sh
  ```
  Exigir **exit code 0** e validar boot limpo com `timeout 6 quickshell -v -p ~/arzon130/modules/home/dots/quickshell` (0 `ERROR:`, 0 `WARN scene:`, 0 binding loops, 0 `j/clients` no boot).

## Performance 180Hz / Direct Scanout (0% CPU em Idle)
- Todos os painéis, overlays, menus e popups sob demanda devem usar `LazyLoader`.
- Janelas/camadas click-through devem definir `mask: Region {}` quando inativas/vazias.
- Desconectar/pausar timers, ondas Cava, animações de preview e `secondPrecision` sempre que o painel/aba estiver fechado, em tela cheia ou em `Game Mode`.
- Respeitar `reducedMotion` (`Theme.animScale <= 0.001 || HardwareService.gameMode`) em todas as transições e pulsos.
- Miniaturas transitórias (wallpapers, notificações, capas temporárias) devem usar `asynchronous: true` e `cache: false` com `sourceSize` inteiro.

## Compatibilidade, Controles e `My Music`
- Em `modules/home/dots/quickshell/Prefs.qml`, **preservar 100% das chaves existentes** (apenas adicionar novas quando necessário, com valor padrão seguro).
- Manter passo de **`1%` (`0.01`)** com arredondamento `Math.round(vol * 100) / 100` em todo scroll de mouse sobre controles de volume.
- **UI 100% em inglês** (rótulos, tooltips, seções do `SettingsHub`, notificações e banners de erro).
- **Estabilidade do `My Music` (`scripts/mpv-guard.lua` e `scripts/media-ctl.sh`):**
  - Nunca usar `loadfile <url> replace` em cima de uma playlist ativa (preservar a fila `.m3u` intacta em retries HLS in-place).
  - Zerar contador de falhas consecutivas quando uma faixa começar a tocar de fato; parar com `stopped_error` apenas após 3 falhas consecutivas.
  - Preservar proteção contra flash de `watch?v=...`, fallback de capas (`mqdefault.jpg`) e escrita atômica de estado.
- Validar qualquer edição em scripts `.sh` com `bash -n`.
