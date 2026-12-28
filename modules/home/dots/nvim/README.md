# Neovim 0.12 (`modules/home/dots/nvim/`)

Configuração modular 100% em Lua para **Neovim 0.12+**, integrada aos LSPs e formatadores declarados em [`modules/home/packages.nix`](../../packages.nix) (sem `mason.nvim`) e sincronizada ao vivo com a paleta Material 3 do desktop.

## Estrutura

- [`init.lua`](init.lua): habilita `vim.loader.enable()`, desativa built-ins/providers desnecessários, inicializa módulos essenciais, carrega `lazy.nvim` e adia o setup de LSP para `BufReadPre`/`BufNewFile`.
- `lua/arzon/`:
  - `options.lua`: `winborder = "rounded"`, clipboard Wayland, undo persistente, registro de `.qml` como `qmljs`.
  - `theme.lua`: tema Material 3 transparente (`bg = "NONE"`) que lê `~/.cache/arzon/nvim-palette.lua` via `vim.uv.new_fs_event` (zero polling em idle, fallback dark seguro).
  - `lsp.lua`: configuração nativa via `vim.lsp.config` / `vim.lsp.enable` (`nixd`, `qmlls`, `lua_ls`, `basedpyright`, `ruff`, `vtsls`, `clangd`, `bashls`) habilitando apenas binários presentes no `PATH`.
  - `statusline.lua`: statusline própria em Lua com pílulas Material 3 adaptativas.
  - `keymaps.lua` e `autocmds.lua`: atalhos globais, realce de yank, criação de diretórios ao salvar e ativação lazy de Treesitter.
- `lua/plugins/`:
  - `snacks.lua`: dashboard, picker, indent, notifier, bufdelete e terminal flutuante.
  - `completion.lua`: `blink.cmp` (fuzzy em Lua puro compatível com NixOS, lazy em `InsertEnter`/`CmdlineEnter`).
  - `editor.lua`: `oil.nvim`, `flash.nvim`, `which-key.nvim`, `gitsigns.nvim`, `nvim-autopairs`, `mini.icons`, `mini.surround`.
  - `formatting.lua`: `conform.nvim` (`stylua`, `nixfmt`, `ruff_format`, `clang-format`, `shfmt`, `qmlformat`).
  - `treesitter.lua`: `nvim-treesitter` (`branch = "main"`).

## Validação Headless

```bash
nvim --headless --startuptime /tmp/nvim-startup.log +qa && tail -n 5 /tmp/nvim-startup.log
```
