local opt = vim.opt

-- Global Material 3 rounded float borders (Neovim 0.11/0.12 native)
vim.o.winborder = "rounded"

-- Line numbers & gutter
opt.number = true
opt.relativenumber = true
opt.signcolumn = "yes"
opt.cursorline = true

-- Clipboard & persistence
opt.clipboard = "unnamedplus"
opt.undofile = true
opt.undolevels = 10000
opt.swapfile = false
opt.backup = false

-- Search
opt.ignorecase = true
opt.smartcase = true
opt.inccommand = "split"

-- Indentation
opt.expandtab = true
opt.shiftwidth = 2
opt.tabstop = 2
opt.softtabstop = 2
opt.smartindent = true
opt.shiftround = true

-- Layout & scrolling
opt.scrolloff = 8
opt.sidescrolloff = 8
opt.smoothscroll = true
opt.splitright = true
opt.splitbelow = true
opt.wrap = false
opt.linebreak = true

-- UI & responsiveness
opt.termguicolors = true
opt.laststatus = 3
opt.showmode = false
opt.ruler = false
opt.updatetime = 250
opt.timeoutlen = 300
opt.pumheight = 10
opt.confirm = true
opt.completeopt = "menu,menuone,noselect"
opt.shortmess:append("I")
opt.list = true
opt.listchars = { tab = "» ", trail = "·", nbsp = "␣" }
opt.fillchars = {
  eob = " ",
  fold = " ",
  foldopen = "",
  foldclose = "",
  foldsep = " ",
}

-- Format-on-save default toggle (<leader>uf)
vim.g.arzon_autoformat = true

-- Register .qml files cleanly for Quickshell editing
vim.filetype.add({
  extension = {
    qml = "qmljs",
  },
})
