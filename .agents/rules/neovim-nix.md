---
trigger: glob
globs: modules/home/dots/nvim/**, modules/home/*.nix
description: Regras para Neovim 0.12.4 nativo, compatibilidade NixOS, LSPs no PATH e integração Material 3.
---

# Regras Neovim 0.12.4 & Módulos Home Nix

## APIs Nativas do Neovim 0.12.4
- Manter `vim.loader.enable()` no topo absoluto de `modules/home/dots/nvim/init.lua` (antes de qualquer `require`).
- Configurar LSP exclusivamente via API nativa `vim.lsp.config` e `vim.lsp.enable` em `modules/home/dots/nvim/lua/arzon/lsp.lua`.
- Manter `vim.o.winborder = "rounded"` e watcher de tema via `vim.uv.new_fs_event` (zero polling em idle).
- **NUNCA** introduzir `mason.nvim` nem chamadas legadas `require("lspconfig").<server>.setup`.

## Compatibilidade Estrita com NixOS
- Todos os LSPs, formatadores e ferramentas de build (`tree-sitter`, `gcc`, `nixd`, `nixfmt`, `qt6.qtdeclarative`, `lua-language-server`, `stylua`, `basedpyright`, `ruff`, `vtsls`, `clang-tools`, `bash-language-server`, `shfmt`) são declarados em `modules/home/packages.nix`.
- Antes de editar `modules/home/packages.nix`, validar cada atributo via `nix eval` contra o `nixpkgs` da flake e checar duplicatas com `grep -rn`.
- Habilitar cada servidor LSP somente quando `vim.fn.executable(bin) == 1` para evitar erros antes de rebuilds.
- Em `modules/home/dots/nvim/lua/plugins/completion.lua`, manter `blink.cmp` com `fuzzy = { implementation = "lua" }` (sem warnings de dynamic linker no NixOS).
- Em `modules/home/dots/nvim/lua/plugins/treesitter.lua`, manter compatibilidade com a API `main` do Neovim 0.12 (com fallback seguro via `pcall`) e `pcall(vim.treesitter.start, buf)` ignorando buffers de UI.
- Em Python, manter `ruff` com `hoverProvider = false` para não duplicar o hover do `basedpyright`; em QML, manter `qmlls` com `root_markers = { "shell.qml", ".qmlls.ini", "qmldir", ".git" }` e `workspace_required = true`.

## Visual, Performance & Idioma
- **UI 100% em inglês** (descrições de keymaps, dashboard, notificações e statusline).
- Em `modules/home/dots/nvim/lua/arzon/theme.lua`: manter fundo principal transparente (`bg = "NONE"`), leitura segura de `~/.cache/arzon/nvim-palette.lua` com fallback dark, dedupe de redraws por assinatura da paleta e limpeza dos handles (`fs_event` e timer) em `VimLeavePre`.
- Manter lazy-loading agressivo (`BufReadPre`/`BufNewFile` para LSP, `InsertEnter` para completion/autopairs, `keys`/`cmd` para Oil/Flash/Conform) com **meta de startup headless < 25 ms**.

## Validação Obrigatória
- Checar sintaxe LuaJIT em todos os `.lua` via `nvim --headless -u NONE` (`loadfile`).
- Rodar `nix-instantiate --parse` em todo `.nix` alterado.
- Confirmar boot headless com `nvim --headless +qa` retornando **0 erros Lua** e **0 warnings de deprecação**.
