local has_lazygit = vim.fn.executable("lazygit") == 1

local keys = {
  {
    "<leader>ff",
    function()
      Snacks.picker.files()
    end,
    desc = "Find files",
  },
  {
    "<leader>fg",
    function()
      Snacks.picker.grep()
    end,
    desc = "Live grep",
  },
  {
    "<leader>fb",
    function()
      Snacks.picker.buffers()
    end,
    desc = "Find buffers",
  },
  {
    "<leader>fr",
    function()
      Snacks.picker.recent()
    end,
    desc = "Recent files",
  },
  {
    "<leader>fp",
    function()
      Snacks.picker.projects()
    end,
    desc = "Switch project",
  },
  {
    "<leader>fq",
    function()
      Snacks.picker.qflist()
    end,
    desc = "Quickfix list",
  },
  {
    "<leader>fk",
    function()
      Snacks.picker.keymaps()
    end,
    desc = "Find keymaps",
  },
  {
    "<leader>fd",
    function()
      Snacks.picker.diagnostics()
    end,
    desc = "Workspace diagnostics",
  },
  {
    "<leader>fD",
    function()
      Snacks.picker.diagnostics_buffer()
    end,
    desc = "Buffer diagnostics",
  },
  {
    "<leader>tt",
    function()
      Snacks.terminal.toggle(nil, { win = { style = "float", border = "rounded" } })
    end,
    desc = "Toggle floating terminal",
  },
  {
    "<C-\\>",
    function()
      Snacks.terminal.toggle(nil, { win = { style = "float", border = "rounded" } })
    end,
    mode = { "n", "t" },
    desc = "Toggle floating terminal",
  },
}

if has_lazygit then
  table.insert(keys, {
    "<leader>gg",
    function()
      Snacks.lazygit()
    end,
    desc = "Open Lazygit",
  })
end

return {
  {
    "folke/snacks.nvim",
    priority = 1000,
    lazy = false,
    opts = {
      bigfile = { enabled = true },
      quickfile = { enabled = true },
      bufdelete = { enabled = true },
      input = { enabled = true },
      lazygit = { enabled = has_lazygit },
      dashboard = {
        enabled = true,
        preset = {
          header = table.concat({
            "   ▄▀█ █▀█ ▀█ █▀█ █▄░█",
            "   █▀█ █▀▄ █▄ █▄█ █░▀█",
            "        N E O V I M",
          }, "\n"),
          keys = {
            {
              icon = "󰈞 ",
              key = "f",
              desc = "Find File",
              action = ":lua Snacks.picker.files()",
            },
            {
              icon = "󰋚 ",
              key = "r",
              desc = "Recent Files",
              action = ":lua Snacks.picker.recent()",
            },
            {
              icon = "󰱼 ",
              key = "g",
              desc = "Live Grep",
              action = ":lua Snacks.picker.grep()",
            },
            {
              icon = "󱄅 ",
              key = "d",
              desc = "arzon130 Dotfiles",
              action = ":lua Snacks.picker.files({ cwd = vim.fn.expand('~/arzon130') })",
            },
            {
              icon = "󰖲 ",
              key = "s",
              desc = "Quickshell",
              action = ":lua Snacks.picker.files({ cwd = vim.fn.expand('~/arzon130/modules/home/dots/quickshell') })",
            },
            {
              icon = " ",
              key = "n",
              desc = "Neovim Config",
              action = ":lua Snacks.picker.files({ cwd = vim.fn.expand('~/arzon130/modules/home/dots/nvim') })",
            },
            {
              icon = "󰒲 ",
              key = "l",
              desc = "Lazy Plugins",
              action = ":Lazy",
            },
            {
              icon = "󰗼 ",
              key = "q",
              desc = "Quit",
              action = ":qa",
            },
          },
        },
        sections = {
          { section = "header" },
          { section = "keys", gap = 1, padding = 1 },
          { section = "startup" },
        },
      },
      picker = {
        enabled = true,
        ui_select = true,
        layout = {
          preset = "default",
        },
      },
      indent = {
        enabled = true,
        animate = { enabled = false },
        indent = {
          char = "▏",
          hl = "SnacksIndent",
        },
        scope = {
          enabled = true,
          char = "▏",
          hl = "SnacksIndentScope",
        },
      },
      notifier = {
        enabled = true,
        timeout = 3000,
        style = "compact",
      },
      terminal = {
        enabled = true,
        win = {
          style = "float",
          border = "rounded",
          width = 0.84,
          height = 0.80,
        },
      },
    },
    keys = keys,
  },
}
