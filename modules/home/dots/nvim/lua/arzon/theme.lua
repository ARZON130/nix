-- Arzon Material 3 Expressive Transparent Theme with Live Wallpaper Sync
-- Watches ~/.cache/arzon/ via vim.uv.new_fs_event (debounced, 0% idle polling).

local M = {}

local CACHE_DIR = (vim.env.XDG_CACHE_HOME or (vim.env.HOME .. "/.cache")) .. "/arzon"
local PALETTE_FILE = CACHE_DIR .. "/nvim-palette.lua"

local FALLBACK = {
  bg = "#12131c",
  surface = "#1b1c28",
  surface_high = "#252736",
  surface_highest = "#303347",
  fg = "#e3e2f0",
  fg_muted = "#9b9ab0",
  primary = "#a5c8ff",
  on_primary = "#0d1f3c",
  secondary = "#bdc5eb",
  tertiary = "#c5c1f9",
  error = "#ffb4ab",
  on_error = "#690005",
  border = "#44475a",
}

M.palette = vim.deepcopy(FALLBACK)

local fs_event = nil
local debounce_timer = nil
local last_signature = nil

local function hex_to_rgb(hex)
  if type(hex) ~= "string" then
    return 0, 0, 0
  end
  local clean = hex:gsub("^#", "")
  if #clean ~= 6 then
    return 0, 0, 0
  end
  return tonumber(clean:sub(1, 2), 16) or 0,
    tonumber(clean:sub(3, 4), 16) or 0,
    tonumber(clean:sub(5, 6), 16) or 0
end

local function blend(fg_hex, bg_hex, alpha)
  local fr, fg_c, fb = hex_to_rgb(fg_hex)
  local br, bg_c, bb = hex_to_rgb(bg_hex)
  local function ch(f, b)
    return math.floor(math.min(255, math.max(0, (alpha * f) + ((1 - alpha) * b) + 0.5)))
  end
  return string.format("#%02x%02x%02x", ch(fr, br), ch(fg_c, bg_c), ch(fb, bb))
end

local function valid_hex(v)
  return type(v) == "string" and v:match("^#%x%x%x%x%x%x$") ~= nil
end

local function load_palette()
  local merged = vim.deepcopy(FALLBACK)
  if vim.uv.fs_stat(PALETTE_FILE) then
    local ok, data = pcall(dofile, PALETTE_FILE)
    if ok and type(data) == "table" then
      for k, v in pairs(data) do
        if valid_hex(v) then
          merged[k] = v
        end
      end
    end
  end
  if not valid_hex(merged.surface_highest) then
    merged.surface_highest = blend(merged.fg, merged.surface_high, 0.08)
  end
  return merged
end

local function set_hl(group, opts)
  vim.api.nvim_set_hl(0, group, opts)
end

function M.apply(notify)
  local p = load_palette()
  local sig = table.concat({
    p.bg,
    p.surface,
    p.surface_high,
    p.surface_highest,
    p.fg,
    p.fg_muted,
    p.primary,
    p.on_primary,
    p.secondary,
    p.tertiary,
    p.error,
    p.border,
  }, "|")

  -- Skip redundant re-application & redraws when fs_event fires multiple times for the same palette
  if not notify and sig == last_signature then
    return
  end
  last_signature = sig
  M.palette = p

  vim.o.background = "dark"
  vim.g.colors_name = "arzon-m3"

  -- Derived tonal Material 3 surfaces & accents (tuned for legibility over transparent blur)
  local border_soft = blend(p.border, p.primary, 0.22)
  local cursorline_bg = blend(p.primary, p.bg, 0.11)
  local visual_bg = blend(p.primary, p.bg, 0.25)
  local search_bg = blend(p.tertiary, p.bg, 0.30)
  local cur_search_bg = p.primary
  local match_bg = blend(p.primary, p.surface_high, 0.32)
  local indent_fg = blend(p.border, p.bg, 0.36)
  local indent_scope = blend(p.primary, p.fg, 0.18)
  local comment_fg = blend(p.fg_muted, p.bg, 0.86)
  local line_nr_fg = blend(p.fg_muted, p.bg, 0.68)

  local ok_col = blend(p.tertiary, "#7bd88f", 0.45)
  local warn_col = blend(p.secondary, "#f5c97a", 0.50)
  local info_col = p.primary
  local hint_col = p.tertiary

  local diff_add_bg = blend(ok_col, p.bg, 0.18)
  local diff_chg_bg = blend(p.secondary, p.bg, 0.18)
  local diff_del_bg = blend(p.error, p.bg, 0.20)

  local err_bg = blend(p.error, p.bg, 0.18)
  local warn_bg = blend(warn_col, p.bg, 0.18)
  local info_bg = blend(info_col, p.bg, 0.18)
  local hint_bg = blend(hint_col, p.bg, 0.18)

  local groups = {
    -- Core Editor (transparent main canvas aligned with Hyprland blur)
    Normal = { fg = p.fg, bg = "NONE" },
    NormalNC = { fg = p.fg, bg = "NONE" },
    EndOfBuffer = { fg = p.bg, bg = "NONE" },
    SignColumn = { fg = p.fg_muted, bg = "NONE" },
    FoldColumn = { fg = p.fg_muted, bg = "NONE" },
    LineNr = { fg = line_nr_fg, bg = "NONE" },
    CursorLineNr = { fg = p.primary, bg = cursorline_bg, bold = true },
    CursorLine = { bg = cursorline_bg },
    CursorColumn = { bg = cursorline_bg },
    ColorColumn = { bg = p.surface },
    VertSplit = { fg = border_soft, bg = "NONE" },
    WinSeparator = { fg = border_soft, bg = "NONE" },
    StatusLine = { fg = p.fg, bg = "NONE" },
    StatusLineNC = { fg = p.fg_muted, bg = "NONE" },
    WinBar = { fg = p.fg, bg = "NONE" },
    WinBarNC = { fg = p.fg_muted, bg = "NONE" },
    TabLine = { fg = p.fg_muted, bg = p.surface },
    TabLineSel = { fg = p.on_primary, bg = p.primary, bold = true },
    TabLineFill = { bg = "NONE" },

    -- Floating Windows & Popups
    NormalFloat = { fg = p.fg, bg = p.surface },
    FloatBorder = { fg = border_soft, bg = p.surface },
    FloatTitle = { fg = p.primary, bg = p.surface, bold = true },
    FloatFooter = { fg = p.fg_muted, bg = p.surface },
    Pmenu = { fg = p.fg, bg = p.surface },
    PmenuSel = { fg = p.on_primary, bg = p.primary, bold = true },
    PmenuSbar = { bg = p.surface_high },
    PmenuThumb = { bg = p.border },
    PmenuKind = { fg = p.tertiary, bg = p.surface },
    PmenuExtra = { fg = p.fg_muted, bg = p.surface },

    -- Selection, Search & UI Feedback
    Visual = { bg = visual_bg },
    VisualNOS = { bg = visual_bg },
    Search = { fg = p.fg, bg = search_bg },
    IncSearch = { fg = p.on_primary, bg = cur_search_bg, bold = true },
    CurSearch = { fg = p.on_primary, bg = cur_search_bg, bold = true },
    Substitute = { fg = p.on_primary, bg = p.error, bold = true },
    MatchParen = { fg = p.primary, bg = match_bg, bold = true },
    Folded = { fg = p.fg_muted, bg = p.surface },
    NonText = { fg = indent_fg },
    Whitespace = { fg = indent_fg },
    SpecialKey = { fg = indent_fg },
    Title = { fg = p.primary, bold = true },
    Directory = { fg = p.primary, bold = true },
    Conceal = { fg = p.fg_muted },
    ModeMsg = { fg = p.primary, bold = true },
    MoreMsg = { fg = p.tertiary, bold = true },
    Question = { fg = p.tertiary, bold = true },
    WarningMsg = { fg = warn_col, bold = true },
    ErrorMsg = { fg = p.error, bold = true },
    QuickFixLine = { bg = visual_bg, bold = true },
    YankHighlight = { fg = p.on_primary, bg = p.primary },

    -- Diff
    DiffAdd = { bg = diff_add_bg },
    DiffChange = { bg = diff_chg_bg },
    DiffDelete = { fg = p.error, bg = diff_del_bg },
    DiffText = { bg = blend(p.primary, p.bg, 0.28), bold = true },

    -- Standard Syntax
    Comment = { fg = comment_fg, italic = true },
    Constant = { fg = p.tertiary },
    String = { fg = ok_col },
    Character = { fg = ok_col },
    Number = { fg = p.tertiary },
    Boolean = { fg = p.tertiary, bold = true },
    Float = { fg = p.tertiary },
    Identifier = { fg = p.fg },
    Function = { fg = p.primary },
    Statement = { fg = p.secondary },
    Conditional = { fg = p.secondary, italic = true },
    Repeat = { fg = p.secondary, italic = true },
    Label = { fg = p.secondary },
    Operator = { fg = p.fg_muted },
    Keyword = { fg = p.secondary, italic = true },
    Exception = { fg = p.error },
    PreProc = { fg = p.tertiary },
    Include = { fg = p.secondary },
    Define = { fg = p.secondary },
    Macro = { fg = p.tertiary },
    Type = { fg = warn_col },
    StorageClass = { fg = p.secondary },
    Structure = { fg = warn_col },
    Typedef = { fg = warn_col },
    Special = { fg = p.primary },
    SpecialChar = { fg = p.tertiary },
    Tag = { fg = p.primary },
    Delimiter = { fg = p.fg_muted },
    SpecialComment = { fg = p.fg_muted, italic = true },
    Underlined = { underline = true },
    Error = { fg = p.error, bold = true },
    Todo = { fg = p.on_primary, bg = p.tertiary, bold = true },

    -- Treesitter
    ["@comment"] = { link = "Comment" },
    ["@keyword"] = { fg = p.secondary, italic = true },
    ["@keyword.function"] = { fg = p.secondary, italic = true },
    ["@keyword.return"] = { fg = p.secondary, italic = true, bold = true },
    ["@keyword.operator"] = { fg = p.secondary },
    ["@keyword.import"] = { fg = p.secondary },
    ["@function"] = { fg = p.primary },
    ["@function.builtin"] = { fg = p.primary, italic = true },
    ["@function.call"] = { fg = p.primary },
    ["@function.method"] = { fg = p.primary },
    ["@function.method.call"] = { fg = p.primary },
    ["@constructor"] = { fg = warn_col },
    ["@variable"] = { fg = p.fg },
    ["@variable.builtin"] = { fg = p.error, italic = true },
    ["@variable.parameter"] = { fg = blend(p.fg, p.tertiary, 0.35), italic = true },
    ["@variable.member"] = { fg = blend(p.fg, p.primary, 0.25) },
    ["@property"] = { fg = blend(p.fg, p.primary, 0.25) },
    ["@string"] = { fg = ok_col },
    ["@string.escape"] = { fg = p.tertiary, bold = true },
    ["@string.regexp"] = { fg = p.tertiary },
    ["@character"] = { fg = ok_col },
    ["@number"] = { fg = p.tertiary },
    ["@boolean"] = { fg = p.tertiary, bold = true },
    ["@constant"] = { fg = p.tertiary },
    ["@constant.builtin"] = { fg = p.tertiary, bold = true },
    ["@type"] = { fg = warn_col },
    ["@type.builtin"] = { fg = warn_col, italic = true },
    ["@operator"] = { fg = p.fg_muted },
    ["@punctuation.bracket"] = { fg = p.fg_muted },
    ["@punctuation.delimiter"] = { fg = p.fg_muted },
    ["@punctuation.special"] = { fg = p.primary },
    ["@tag"] = { fg = p.primary },
    ["@tag.attribute"] = { fg = p.tertiary, italic = true },
    ["@tag.delimiter"] = { fg = p.fg_muted },
    ["@markup.heading"] = { fg = p.primary, bold = true },
    ["@markup.strong"] = { bold = true },
    ["@markup.italic"] = { italic = true },
    ["@markup.raw"] = { fg = ok_col },
    ["@markup.link"] = { fg = p.primary, underline = true },
    ["@markup.link.url"] = { fg = p.tertiary, underline = true },
    ["@markup.list"] = { fg = p.primary },
    ["@diff.plus"] = { fg = ok_col },
    ["@diff.minus"] = { fg = p.error },
    ["@diff.delta"] = { fg = p.secondary },

    -- Diagnostics & LSP
    DiagnosticError = { fg = p.error },
    DiagnosticWarn = { fg = warn_col },
    DiagnosticInfo = { fg = info_col },
    DiagnosticHint = { fg = hint_col },
    DiagnosticOk = { fg = ok_col },
    DiagnosticVirtualTextError = { fg = p.error, bg = err_bg, italic = true },
    DiagnosticVirtualTextWarn = { fg = warn_col, bg = warn_bg, italic = true },
    DiagnosticVirtualTextInfo = { fg = info_col, bg = info_bg, italic = true },
    DiagnosticVirtualTextHint = { fg = hint_col, bg = hint_bg, italic = true },
    DiagnosticUnderlineError = { undercurl = true, sp = p.error },
    DiagnosticUnderlineWarn = { undercurl = true, sp = warn_col },
    DiagnosticUnderlineInfo = { undercurl = true, sp = info_col },
    DiagnosticUnderlineHint = { undercurl = true, sp = hint_col },
    LspReferenceText = { bg = p.surface_high },
    LspReferenceRead = { bg = p.surface_high },
    LspReferenceWrite = { bg = match_bg },
    LspSignatureActiveParameter = { fg = p.primary, bg = p.surface_high, bold = true },
    LspInlayHint = { fg = comment_fg, bg = "NONE", italic = true },

    -- GitSigns
    GitSignsAdd = { fg = ok_col, bg = "NONE" },
    GitSignsChange = { fg = p.secondary, bg = "NONE" },
    GitSignsDelete = { fg = p.error, bg = "NONE" },
    GitSignsCurrentLineBlame = { fg = comment_fg, italic = true },

    -- Snacks.nvim (Dashboard, Picker, Indent, Notifier)
    SnacksDashboardHeader = { fg = p.primary, bold = true },
    SnacksDashboardIcon = { fg = p.primary },
    SnacksDashboardKey = { fg = p.tertiary, bold = true },
    SnacksDashboardDesc = { fg = p.fg },
    SnacksDashboardFooter = { fg = p.fg_muted, italic = true },
    SnacksDashboardSpecial = { fg = p.secondary, bold = true },
    SnacksPicker = { fg = p.fg, bg = p.surface },
    SnacksPickerBorder = { fg = border_soft, bg = p.surface },
    SnacksPickerTitle = { fg = p.on_primary, bg = p.primary, bold = true },
    SnacksPickerInput = { fg = p.fg, bg = p.surface_high },
    SnacksPickerInputBorder = { fg = border_soft, bg = p.surface_high },
    SnacksPickerInputTitle = { fg = p.on_primary, bg = p.primary, bold = true },
    SnacksPickerPrompt = { fg = p.primary, bg = p.surface_high, bold = true },
    SnacksPickerList = { fg = p.fg, bg = p.surface },
    SnacksPickerListCursorLine = { bg = p.surface_high, bold = true },
    SnacksPickerMatch = { fg = p.primary, bold = true },
    SnacksPickerDir = { fg = p.fg_muted },
    SnacksPickerPreview = { fg = p.fg, bg = p.surface },
    SnacksPickerPreviewBorder = { fg = border_soft, bg = p.surface },
    SnacksPickerPreviewTitle = { fg = p.primary, bg = p.surface, bold = true },
    SnacksIndent = { fg = indent_fg },
    SnacksIndentScope = { fg = indent_scope },
    SnacksNotifierInfo = { fg = p.fg, bg = p.surface },
    SnacksNotifierWarn = { fg = p.fg, bg = p.surface },
    SnacksNotifierError = { fg = p.fg, bg = p.surface },
    SnacksNotifierBorderInfo = { fg = border_soft, bg = p.surface },
    SnacksNotifierBorderWarn = { fg = warn_col, bg = p.surface },
    SnacksNotifierBorderError = { fg = p.error, bg = p.surface },
    SnacksNotifierIconInfo = { fg = p.primary, bg = p.surface },
    SnacksNotifierIconWarn = { fg = warn_col, bg = p.surface },
    SnacksNotifierIconError = { fg = p.error, bg = p.surface },
    SnacksNotifierTitleInfo = { fg = p.primary, bg = p.surface, bold = true },
    SnacksNotifierTitleWarn = { fg = warn_col, bg = p.surface, bold = true },
    SnacksNotifierTitleError = { fg = p.error, bg = p.surface, bold = true },

    -- Blink.cmp
    BlinkCmpMenu = { fg = p.fg, bg = p.surface },
    BlinkCmpMenuBorder = { fg = border_soft, bg = p.surface },
    BlinkCmpMenuSelection = { fg = p.on_primary, bg = p.primary, bold = true },
    BlinkCmpDoc = { fg = p.fg, bg = p.surface },
    BlinkCmpDocBorder = { fg = border_soft, bg = p.surface },
    BlinkCmpSignatureHelp = { fg = p.fg, bg = p.surface },
    BlinkCmpSignatureHelpBorder = { fg = border_soft, bg = p.surface },
    BlinkCmpLabel = { fg = p.fg },
    BlinkCmpLabelDeprecated = { fg = p.fg_muted, strikethrough = true },
    BlinkCmpLabelMatch = { fg = p.primary, bold = true },
    BlinkCmpKind = { fg = p.tertiary },
    BlinkCmpKindFunction = { fg = p.primary },
    BlinkCmpKindMethod = { fg = p.primary },
    BlinkCmpKindVariable = { fg = p.fg },
    BlinkCmpKindKeyword = { fg = p.secondary },
    BlinkCmpKindSnippet = { fg = ok_col },
    BlinkCmpKindClass = { fg = warn_col },
    BlinkCmpKindInterface = { fg = warn_col },
    BlinkCmpKindModule = { fg = p.tertiary },
    BlinkCmpGhostText = { fg = comment_fg, italic = true },

    -- Oil.nvim
    OilDir = { fg = p.primary, bold = true },
    OilDirIcon = { fg = p.primary },
    OilFile = { fg = p.fg },
    OilLink = { fg = p.tertiary, italic = true },
    OilLinkTarget = { fg = p.fg_muted },
    OilCreate = { fg = ok_col, bold = true },
    OilDelete = { fg = p.error, bold = true },
    OilMove = { fg = warn_col, bold = true },
    OilCopy = { fg = p.secondary, bold = true },

    -- Flash.nvim
    FlashBackdrop = { fg = comment_fg },
    FlashMatch = { fg = p.fg, bg = p.surface_high, bold = true },
    FlashCurrent = { fg = p.on_primary, bg = p.tertiary, bold = true },
    FlashLabel = { fg = p.on_primary, bg = p.primary, bold = true },

    -- WhichKey.nvim
    WhichKey = { fg = p.primary, bold = true },
    WhichKeyNormal = { fg = p.fg, bg = p.surface },
    WhichKeyBorder = { fg = border_soft, bg = p.surface },
    WhichKeyTitle = { fg = p.primary, bg = p.surface, bold = true },
    WhichKeyGroup = { fg = p.tertiary, bold = true },
    WhichKeyDesc = { fg = p.fg },
    WhichKeySeparator = { fg = p.fg_muted },
    WhichKeyValue = { fg = p.fg_muted },

    -- Pure-Lua Statusline (Material 3 Expressive pills)
    ArzonStModeNormal = { fg = p.on_primary, bg = p.primary, bold = true },
    ArzonStModeNormalCap = { fg = p.primary, bg = "NONE" },
    ArzonStModeInsert = { fg = p.on_primary, bg = p.tertiary, bold = true },
    ArzonStModeInsertCap = { fg = p.tertiary, bg = "NONE" },
    ArzonStModeVisual = { fg = p.on_primary, bg = p.secondary, bold = true },
    ArzonStModeVisualCap = { fg = p.secondary, bg = "NONE" },
    ArzonStModeReplace = { fg = p.on_primary, bg = p.error, bold = true },
    ArzonStModeReplaceCap = { fg = p.error, bg = "NONE" },
    ArzonStModeCommand = { fg = p.on_primary, bg = warn_col, bold = true },
    ArzonStModeCommandCap = { fg = warn_col, bg = "NONE" },
    ArzonStModeTerminal = { fg = p.on_primary, bg = ok_col, bold = true },
    ArzonStModeTerminalCap = { fg = ok_col, bg = "NONE" },
    ArzonStPill = { fg = p.fg, bg = p.surface },
    ArzonStPillCap = { fg = p.surface, bg = "NONE" },
    ArzonStFile = { fg = p.fg, bg = p.surface, bold = true },
    ArzonStMuted = { fg = p.fg_muted, bg = "NONE" },
    ArzonStGit = { fg = p.secondary, bg = "NONE", bold = true },
    ArzonStGitAdd = { fg = ok_col, bg = "NONE" },
    ArzonStGitChange = { fg = p.secondary, bg = "NONE" },
    ArzonStGitDelete = { fg = p.error, bg = "NONE" },
    ArzonStDiagError = { fg = p.error, bg = "NONE", bold = true },
    ArzonStDiagWarn = { fg = warn_col, bg = "NONE", bold = true },
    ArzonStDiagInfo = { fg = info_col, bg = "NONE" },
    ArzonStDiagHint = { fg = hint_col, bg = "NONE" },
    ArzonStLsp = { fg = p.primary, bg = "NONE" },
    ArzonStPos = { fg = p.fg, bg = p.surface, bold = true },
  }

  for name, spec in pairs(groups) do
    set_hl(name, spec)
  end

  vim.api.nvim_exec_autocmds("User", { pattern = "ArzonThemeReloaded", modeline = false })
  pcall(vim.cmd, "redrawstatus")

  if notify then
    vim.notify("Material 3 palette reloaded", vim.log.levels.INFO, { title = "Arzon Theme" })
  end
end

local function stop_watcher()
  if debounce_timer then
    pcall(function()
      debounce_timer:stop()
      debounce_timer:close()
    end)
    debounce_timer = nil
  end
  if fs_event then
    pcall(function()
      fs_event:stop()
      fs_event:close()
    end)
    fs_event = nil
  end
end

local function start_watcher()
  stop_watcher()
  if not vim.uv.fs_stat(CACHE_DIR) then
    pcall(vim.fn.mkdir, CACHE_DIR, "p")
  end
  if not vim.uv.fs_stat(CACHE_DIR) then
    return
  end

  local handle = vim.uv.new_fs_event()
  if not handle then
    return
  end

  local timer = vim.uv.new_timer()
  debounce_timer = timer
  fs_event = handle

  local ok = pcall(handle.start, handle, CACHE_DIR, {}, function(err, filename)
    if err then
      return
    end
    if filename and filename ~= "nvim-palette.lua" then
      return
    end
    if not debounce_timer then
      return
    end
    debounce_timer:stop()
    debounce_timer:start(120, 0, function()
      vim.schedule(function()
        M.apply(false)
      end)
    end)
  end)

  if not ok then
    stop_watcher()
  end
end

function M.setup()
  M.apply(false)
  start_watcher()

  vim.api.nvim_create_user_command("ArzonReloadTheme", function()
    M.apply(true)
  end, { desc = "Reload Material 3 wallpaper palette" })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("ArzonThemeWatcher", { clear = true }),
    callback = stop_watcher,
  })
end

return M
