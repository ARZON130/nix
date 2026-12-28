-- Ponto de entrada do Neovim 0.12+ (`arzon130`), 100% em Lua com `vim.loader` nativo.
-- Inicializa opções, tema Material 3 ao vivo, keymaps, autocmds, statusline própria,
-- plugins lazy-loaded (`lazy.nvim`) e LSPs nativos providos declarativamente pelo NixOS.

-- Enable Neovim native Lua bytecode cache before any require()
if vim.loader then
  vim.loader.enable()
end

vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- Disable unused built-in plugins & language providers before runtime sourcing
local disabled_builtins = {
  "gzip",
  "tar",
  "tarPlugin",
  "zip",
  "zipPlugin",
  "tutor",
  "tutor_mode_plugin",
  "tohtml",
  "2html_plugin",
  "matchit",
  "netrw",
  "netrwPlugin",
}
for _, plugin in ipairs(disabled_builtins) do
  vim.g["loaded_" .. plugin] = 1
end

vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_ruby_provider = 0
vim.g.loaded_python3_provider = 0

-- Core modules (lightweight essentials only on startup)
require("arzon.options")
require("arzon.theme").setup()
require("arzon.keymaps")
require("arzon.autocmds")
require("arzon.statusline").setup()

-- Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) and not vim.env.ARZON_SKIP_LAZY_BOOTSTRAP then
  if vim.fn.executable("git") == 1 then
    vim.fn.system({
      "git",
      "clone",
      "--filter=blob:none",
      "--branch=stable",
      "https://github.com/folke/lazy.nvim.git",
      lazypath,
    })
  end
end

if vim.uv.fs_stat(lazypath) then
  vim.opt.rtp:prepend(lazypath)
  local ok_lazy, lazy = pcall(require, "lazy")
  if ok_lazy then
    lazy.setup({
      spec = {
        { import = "plugins" },
      },
      defaults = { lazy = true },
      install = { missing = true },
      checker = { enabled = false },
      change_detection = { enabled = false, notify = false },
      ui = {
        border = "rounded",
        backdrop = 100,
      },
      performance = {
        cache = { enabled = true },
        rtp = {
          disabled_plugins = {
            "2html_plugin",
            "gzip",
            "matchit",
            "netrwPlugin",
            "tarPlugin",
            "tohtml",
            "tutor",
            "zipPlugin",
          },
        },
      },
    })
  end
end

-- Defer native LSP initialization until a real file buffer is opened (0ms dashboard boot cost)
vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
  group = vim.api.nvim_create_augroup("ArzonLspBootstrap", { clear = true }),
  once = true,
  callback = function()
    require("arzon.lsp").setup()
  end,
})
