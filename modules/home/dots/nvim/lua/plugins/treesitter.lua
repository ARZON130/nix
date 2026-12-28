local PARSERS = {
  "lua",
  "nix",
  "qmljs",
  "python",
  "javascript",
  "typescript",
  "cpp",
  "c",
  "bash",
  "json",
  "markdown",
  "markdown_inline",
  "yaml",
  "toml",
}

return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    event = { "BufReadPost", "BufNewFile" },
    cmd = { "TSUpdate", "TSInstall", "TSUninstall", "ArzonInstallParsers" },
    config = function()
      -- Support both Neovim 0.12 `main` branch API and legacy `master` API gracefully
      local ok_configs, ts_configs = pcall(require, "nvim-treesitter.configs")
      if ok_configs then
        ts_configs.setup({
          ensure_installed = PARSERS,
          highlight = { enable = true },
          indent = { enable = true },
        })
        return
      end

      local ok_ts, ts = pcall(require, "nvim-treesitter")
      if not ok_ts then
        return
      end

      ts.setup({})

      local function install_missing(force_notify)
        if vim.fn.executable("tree-sitter") ~= 1 or vim.fn.executable("gcc") ~= 1 then
          if force_notify then
            vim.notify(
              "Install tree-sitter and gcc via NixOS rebuild before compiling parsers",
              vim.log.levels.WARN,
              { title = "Treesitter" }
            )
          end
          return
        end
        local installed = {}
        if type(ts.get_installed) == "function" then
          for _, lang in ipairs(ts.get_installed()) do
            installed[lang] = true
          end
        end
        local missing = {}
        for _, lang in ipairs(PARSERS) do
          local has_native = pcall(vim.treesitter.language.inspect, lang)
          if not installed[lang] and not has_native then
            table.insert(missing, lang)
          end
        end
        if #missing > 0 and type(ts.install) == "function" then
          ts.install(missing)
        end
      end

      vim.api.nvim_create_user_command("ArzonInstallParsers", function()
        install_missing(true)
      end, { desc = "Install configured Treesitter parsers" })

      -- Auto-install missing parsers asynchronously in interactive UI sessions only (never in --headless)
      if #vim.api.nvim_list_uis() > 0 then
        vim.schedule(function()
          install_missing(false)
        end)
      end
    end,
  },
}
