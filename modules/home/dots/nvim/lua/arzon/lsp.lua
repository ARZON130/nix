-- Native Neovim 0.11/0.12 LSP Configuration (NixOS binaries on PATH, no mason.nvim)
-- Deferred to first file open via init.lua so dashboard startup pays 0ms.

local M = {}
local initialized = false

-- Matches blink.cmp.get_lsp_capabilities() without eagerly requiring blink.cmp on BufReadPre,
-- preserving true lazy-loading until InsertEnter/CmdlineEnter while advertising full completion support.
local function get_capabilities()
  return vim.tbl_deep_extend("force", vim.lsp.protocol.make_client_capabilities(), {
    textDocument = {
      completion = {
        completionItem = {
          snippetSupport = true,
          commitCharactersSupport = false,
          documentationFormat = { "markdown", "plaintext" },
          deprecatedSupport = true,
          preselectSupport = false,
          tagSupport = { valueSet = { 1 } },
          insertReplaceSupport = true,
          resolveSupport = {
            properties = {
              "documentation",
              "detail",
              "additionalTextEdits",
              "command",
              "data",
            },
          },
          insertTextModeSupport = {
            valueSet = { 1 },
          },
          labelDetailsSupport = true,
        },
        completionList = {
          itemDefaults = {
            "commitCharacters",
            "editRange",
            "insertTextFormat",
            "insertTextMode",
            "data",
          },
        },
        contextSupport = true,
        insertTextMode = 1,
      },
    },
  })
end

local function configure_diagnostics()
  vim.diagnostic.config({
    underline = true,
    update_in_insert = false,
    severity_sort = true,
    float = {
      border = "rounded",
      source = "if_many",
      focusable = false,
    },
    virtual_text = {
      spacing = 3,
      prefix = "●",
      source = "if_many",
    },
    signs = {
      text = {
        [vim.diagnostic.severity.ERROR] = "󰅚",
        [vim.diagnostic.severity.WARN] = "󰀪",
        [vim.diagnostic.severity.INFO] = "󰋽",
        [vim.diagnostic.severity.HINT] = "󰌶",
      },
    },
  })
end

local function setup_keymaps()
  vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("ArzonLspAttach", { clear = true }),
    callback = function(ev)
      -- Keep Python hover clean: let basedpyright own hover while ruff handles lint/format
      local client = vim.lsp.get_client_by_id(ev.data.client_id)
      if client and client.name == "ruff" then
        client.server_capabilities.hoverProvider = false
      end

      local map = function(mode, lhs, rhs, desc)
        vim.keymap.set(mode, lhs, rhs, { buffer = ev.buf, silent = true, desc = desc })
      end

      local has_snacks, snacks = pcall(require, "snacks")

      map("n", "gd", function()
        if has_snacks and snacks.picker then
          snacks.picker.lsp_definitions()
        else
          vim.lsp.buf.definition()
        end
      end, "Go to definition")

      map("n", "gD", vim.lsp.buf.declaration, "Go to declaration")

      -- Keep Neovim 0.12 native `gr*` defaults (grr/gra/gri/grn/grt) collision-free;
      -- expose Snacks references picker on <leader>lr.
      map("n", "<leader>lr", function()
        if has_snacks and snacks.picker then
          snacks.picker.lsp_references()
        else
          vim.lsp.buf.references()
        end
      end, "List references")

      map("n", "gi", function()
        if has_snacks and snacks.picker then
          snacks.picker.lsp_implementations()
        else
          vim.lsp.buf.implementation()
        end
      end, "Go to implementation")

      map("n", "K", function()
        vim.lsp.buf.hover({ border = "rounded" })
      end, "Hover documentation")

      map({ "n", "v" }, "<leader>ca", vim.lsp.buf.code_action, "Code action")
      map("n", "<leader>cr", vim.lsp.buf.rename, "Rename symbol")
      map("n", "<leader>cd", function()
        vim.diagnostic.open_float({ border = "rounded" })
      end, "Line diagnostics")

      map("n", "[d", function()
        vim.diagnostic.jump({ count = -1, float = true })
      end, "Previous diagnostic")

      map("n", "]d", function()
        vim.diagnostic.jump({ count = 1, float = true })
      end, "Next diagnostic")
    end,
  })
end

function M.setup()
  if initialized then
    return
  end
  initialized = true

  configure_diagnostics()
  setup_keymaps()

  -- Global defaults for all native LSP clients
  vim.lsp.config("*", {
    capabilities = get_capabilities(),
    root_markers = { ".git" },
  })

  local servers = {
    nixd = {
      bin = "nixd",
      config = {
        cmd = { "nixd" },
        filetypes = { "nix" },
        root_markers = { "flake.nix", "default.nix", ".git" },
        workspace_required = false,
        settings = {
          nixd = {
            formatting = { command = { "nixfmt" } },
          },
        },
      },
    },
    qmlls = {
      bin = "qmlls",
      config = {
        cmd = { "qmlls" },
        filetypes = { "qml", "qmljs" },
        root_markers = { "shell.qml", ".qmlls.ini", "qmldir", ".git" },
        workspace_required = true,
      },
    },
    lua_ls = {
      bin = "lua-language-server",
      config = {
        cmd = { "lua-language-server" },
        filetypes = { "lua" },
        root_markers = { ".luarc.json", ".luarc.jsonc", ".stylua.toml", "stylua.toml", ".git" },
        settings = {
          Lua = {
            runtime = { version = "LuaJIT" },
            diagnostics = { globals = { "vim" } },
            workspace = {
              checkThirdParty = false,
              library = { vim.env.VIMRUNTIME },
            },
            telemetry = { enable = false },
            hint = { enable = true },
          },
        },
      },
    },
    basedpyright = {
      bin = "basedpyright-langserver",
      config = {
        cmd = { "basedpyright-langserver", "--stdio" },
        filetypes = { "python" },
        root_markers = { "pyproject.toml", "setup.py", "pyrightconfig.json", "requirements.txt", ".git" },
        settings = {
          basedpyright = {
            analysis = {
              typeCheckingMode = "standard",
              autoSearchPaths = true,
              useLibraryCodeForTypes = true,
            },
          },
        },
      },
    },
    ruff = {
      bin = "ruff",
      config = {
        cmd = { "ruff", "server" },
        filetypes = { "python" },
        root_markers = { "pyproject.toml", "ruff.toml", ".ruff.toml", ".git" },
      },
    },
    vtsls = {
      bin = "vtsls",
      config = {
        cmd = { "vtsls", "--stdio" },
        filetypes = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
        root_markers = { "tsconfig.json", "jsconfig.json", "package.json", ".git" },
      },
    },
    clangd = {
      bin = "clangd",
      config = {
        cmd = { "clangd", "--background-index", "--clang-tidy", "--header-insertion=iwyu" },
        filetypes = { "c", "cpp", "objc", "objcpp" },
        root_markers = { "compile_commands.json", ".clangd", "CMakeLists.txt", "Makefile", ".git" },
      },
    },
    bashls = {
      bin = "bash-language-server",
      config = {
        cmd = { "bash-language-server", "start" },
        filetypes = { "sh", "bash" },
        root_markers = { ".git" },
      },
    },
  }

  -- Enable only servers whose Nix-provided binary is currently on PATH
  for name, spec in pairs(servers) do
    if vim.fn.executable(spec.bin) == 1 then
      vim.lsp.config(name, spec.config)
      vim.lsp.enable(name)
    end
  end
end

return M
