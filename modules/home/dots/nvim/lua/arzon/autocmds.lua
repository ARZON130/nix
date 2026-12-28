local augroup = vim.api.nvim_create_augroup("ArzonCore", { clear = true })

local TS_IGNORED_FT = {
  snacks_dashboard = true,
  snacks_notif = true,
  snacks_picker_list = true,
  snacks_picker_input = true,
  snacks_picker_preview = true,
  oil = true,
  lazy = true,
  help = true,
  qf = true,
  notify = true,
  which_key = true,
  checkhealth = true,
  man = true,
}

local qml_registered = false

-- Highlight yanked text briefly
vim.api.nvim_create_autocmd("TextYankPost", {
  group = augroup,
  callback = function()
    vim.hl.on_yank({ higroup = "YankHighlight", timeout = 160 })
  end,
})

-- Keep splits balanced when terminal window resizes
vim.api.nvim_create_autocmd("VimResized", {
  group = augroup,
  callback = function()
    local current_tab = vim.fn.tabpagenr()
    vim.cmd("tabdo wincmd =")
    vim.cmd("tabnext " .. current_tab)
  end,
})

-- Restore last cursor position when reopening a file (skip commit messages & special buffers)
local CURSOR_RESTORE_IGNORED_FT = {
  gitcommit = true,
  gitrebase = true,
  svn = true,
  hgcommit = true,
}

vim.api.nvim_create_autocmd("BufReadPost", {
  group = augroup,
  callback = function(ev)
    if vim.bo[ev.buf].buftype ~= "" or CURSOR_RESTORE_IGNORED_FT[vim.bo[ev.buf].filetype] then
      return
    end
    local mark = vim.api.nvim_buf_get_mark(ev.buf, '"')
    local lcount = vim.api.nvim_buf_line_count(ev.buf)
    if mark[1] > 0 and mark[1] <= lcount then
      pcall(vim.api.nvim_win_set_cursor, 0, mark)
    end
  end,
})

-- Close utility buffers quickly with q
vim.api.nvim_create_autocmd("FileType", {
  group = augroup,
  pattern = { "help", "qf", "man", "checkhealth", "lspinfo", "notify" },
  callback = function(ev)
    vim.bo[ev.buf].buflisted = false
    vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = ev.buf, silent = true, desc = "Close window" })
  end,
})

-- Reload buffer if modified externally
vim.api.nvim_create_autocmd({ "FocusGained", "TermClose", "TermLeave" }, {
  group = augroup,
  callback = function()
    if vim.o.buftype ~= "nofile" then
      vim.cmd("checktime")
    end
  end,
})

-- Auto-create missing parent directories on save
vim.api.nvim_create_autocmd("BufWritePre", {
  group = augroup,
  callback = function(ev)
    if ev.match:match("^%w%w+:[\\/][\\/]") then
      return
    end
    local file = vim.uv.fs_realpath(ev.match) or ev.match
    vim.fn.mkdir(vim.fn.fnamemodify(file, ":p:h"), "p")
  end,
})

-- Enable native Neovim 0.12 Treesitter highlighting lazily (0ms at startup; silent on UI buffers)
vim.api.nvim_create_autocmd("FileType", {
  group = augroup,
  callback = function(ev)
    local ft = ev.match
    if not ft or ft == "" or TS_IGNORED_FT[ft] or vim.bo[ev.buf].buftype ~= "" then
      return
    end
    if ft == "qml" and not qml_registered then
      qml_registered = true
      pcall(vim.treesitter.language.register, "qmljs", "qml")
    end
    pcall(vim.treesitter.start, ev.buf)
  end,
})
