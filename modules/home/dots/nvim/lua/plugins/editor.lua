return {
  {
    "echasnovski/mini.icons",
    lazy = true,
    opts = {},
    init = function()
      package.preload["nvim-web-devicons"] = function()
        require("mini.icons").mock_nvim_web_devicons()
        return package.loaded["nvim-web-devicons"]
      end
    end,
  },

  {
    "stevearc/oil.nvim",
    dependencies = { "echasnovski/mini.icons" },
    cmd = "Oil",
    init = function()
      -- Load immediately only when Neovim is started with a directory argument
      if vim.fn.argc(-1) == 1 then
        local stat = vim.uv.fs_stat(vim.fn.argv(0))
        if stat and stat.type == "directory" then
          require("oil")
        end
      end
    end,
    keys = {
      { "-", "<cmd>Oil<CR>", desc = "Open parent directory (Oil)" },
      {
        "<leader>e",
        function()
          require("oil").toggle_float()
        end,
        desc = "File explorer (Oil float)",
      },
    },
    opts = {
      default_file_explorer = true,
      skip_confirm_for_simple_edits = true,
      view_options = {
        show_hidden = true,
      },
      float = {
        padding = 3,
        max_width = 96,
        max_height = 30,
        border = "rounded",
        win_options = {
          winblend = 0,
        },
      },
      keymaps = {
        ["q"] = "actions.close",
        ["<Esc>"] = "actions.close",
      },
    },
  },

  {
    "folke/flash.nvim",
    opts = {
      modes = {
        char = { jump_labels = true },
      },
    },
    keys = {
      {
        "s",
        mode = { "n", "x", "o" },
        function()
          require("flash").jump()
        end,
        desc = "Flash jump",
      },
      {
        "S",
        mode = { "n", "x", "o" },
        function()
          require("flash").treesitter()
        end,
        desc = "Flash Treesitter",
      },
    },
  },

  {
    "folke/which-key.nvim",
    event = "VeryLazy",
    opts = {
      preset = "modern",
      delay = 250,
      win = {
        border = "rounded",
      },
      spec = {
        { "<leader>f", group = "Find", icon = "󰍉 " },
        { "<leader>c", group = "Code / LSP", icon = "󰘦 " },
        { "<leader>g", group = "Git", icon = "󰊢 " },
        { "<leader>t", group = "Toggle / Terminal", icon = "󰆍 " },
        { "<leader>u", group = "UI", icon = "󰏘 " },
        { "<leader>b", group = "Buffers", icon = "󰓩 " },
        { "<leader>w", desc = "Save file", icon = "󰆓 " },
        { "<leader>e", desc = "File explorer (Oil float)", icon = "󰉋 " },
        { "<leader>l", desc = "Open Lazy plugin manager", icon = "󰒲 " },
      },
    },
  },

  {
    "lewis6991/gitsigns.nvim",
    event = { "BufReadPre", "BufNewFile" },
    opts = {
      signs = {
        add = { text = "▎" },
        change = { text = "▎" },
        delete = { text = "" },
        topdelete = { text = "" },
        changedelete = { text = "▎" },
        untracked = { text = "▎" },
      },
      signs_staged = {
        add = { text = "▎" },
        change = { text = "▎" },
        delete = { text = "" },
        topdelete = { text = "" },
        changedelete = { text = "▎" },
      },
      preview_config = {
        border = "rounded",
      },
      on_attach = function(bufnr)
        local gs = require("gitsigns")
        local map = function(mode, lhs, rhs, desc)
          vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, silent = true, desc = desc })
        end

        map("n", "]h", function()
          gs.nav_hunk("next")
        end, "Next Git hunk")
        map("n", "[h", function()
          gs.nav_hunk("prev")
        end, "Previous Git hunk")

        map("n", "<leader>gp", gs.preview_hunk, "Preview Git hunk")
        map("n", "<leader>gs", gs.stage_hunk, "Stage Git hunk")
        map("v", "<leader>gs", function()
          gs.stage_hunk({ vim.fn.line("."), vim.fn.line("v") })
        end, "Stage selected Git hunk")
        map("n", "<leader>gr", gs.reset_hunk, "Reset Git hunk")
        map("v", "<leader>gr", function()
          gs.reset_hunk({ vim.fn.line("."), vim.fn.line("v") })
        end, "Reset selected Git hunk")
        map("n", "<leader>gS", gs.stage_buffer, "Stage buffer")
        map("n", "<leader>gu", gs.undo_stage_hunk, "Undo stage hunk")
        map("n", "<leader>gb", function()
          gs.blame_line({ full = true })
        end, "Git blame line")
      end,
    },
  },

  {
    "windwp/nvim-autopairs",
    event = "InsertEnter",
    opts = {
      check_ts = true,
    },
  },

  {
    "echasnovski/mini.surround",
    event = "VeryLazy",
    opts = {},
  },
}
