-- Pure-Lua Material 3 Expressive Statusline (adaptive to narrow splits, zero external plugin)

local M = {}

local MODES = {
  n = { label = "NORMAL", short = "N", hl = "ArzonStModeNormal", cap = "ArzonStModeNormalCap" },
  no = { label = "OP", short = "O", hl = "ArzonStModeNormal", cap = "ArzonStModeNormalCap" },
  i = { label = "INSERT", short = "I", hl = "ArzonStModeInsert", cap = "ArzonStModeInsertCap" },
  ic = { label = "INSERT", short = "I", hl = "ArzonStModeInsert", cap = "ArzonStModeInsertCap" },
  v = { label = "VISUAL", short = "V", hl = "ArzonStModeVisual", cap = "ArzonStModeVisualCap" },
  V = { label = "V-LINE", short = "VL", hl = "ArzonStModeVisual", cap = "ArzonStModeVisualCap" },
  ["\22"] = { label = "V-BLOCK", short = "VB", hl = "ArzonStModeVisual", cap = "ArzonStModeVisualCap" },
  s = { label = "SELECT", short = "S", hl = "ArzonStModeVisual", cap = "ArzonStModeVisualCap" },
  S = { label = "S-LINE", short = "SL", hl = "ArzonStModeVisual", cap = "ArzonStModeVisualCap" },
  R = { label = "REPLACE", short = "R", hl = "ArzonStModeReplace", cap = "ArzonStModeReplaceCap" },
  Rv = { label = "V-REPLACE", short = "VR", hl = "ArzonStModeReplace", cap = "ArzonStModeReplaceCap" },
  c = { label = "COMMAND", short = "C", hl = "ArzonStModeCommand", cap = "ArzonStModeCommandCap" },
  t = { label = "TERMINAL", short = "T", hl = "ArzonStModeTerminal", cap = "ArzonStModeTerminalCap" },
  nt = { label = "TERM", short = "T", hl = "ArzonStModeTerminal", cap = "ArzonStModeTerminalCap" },
}

local function hl(group, text)
  return "%#" .. group .. "#" .. text
end

local function pill(cap_hl, body_hl, text)
  return hl(cap_hl, "") .. hl(body_hl, " " .. text .. " ") .. hl(cap_hl, "")
end

local function mode_segment(compact)
  local code = vim.api.nvim_get_mode().mode
  local info = MODES[code] or MODES[code:sub(1, 1)] or MODES.n
  return pill(info.cap, info.hl, compact and info.short or info.label)
end

local function file_icon(path, ft)
  local ok, icons = pcall(require, "mini.icons")
  if ok then
    local icon = icons.get("file", path ~= "" and path or ft)
    if icon and icon ~= "" then
      return icon .. " "
    end
  end
  return "󰈚 "
end

local function file_segment(compact)
  local buf = vim.api.nvim_get_current_buf()
  local ft = vim.bo[buf].filetype
  if ft == "snacks_dashboard" then
    return ""
  end

  local name = vim.api.nvim_buf_get_name(buf)
  local display
  if name == "" then
    display = "[No Name]"
  elseif ft == "oil" then
    display = name:gsub("^oil://", "")
  else
    display = vim.fn.fnamemodify(name, compact and ":t" or ":~:.")
    if not compact and #display > 42 then
      display = vim.fn.pathshorten(display)
    end
  end

  local flags = {}
  if vim.bo[buf].modified then
    table.insert(flags, "●")
  end
  if vim.bo[buf].readonly or not vim.bo[buf].modifiable then
    table.insert(flags, "󰌾")
  end
  local safe_display = display:gsub("%%", "%%%%")
  local suffix = #flags > 0 and (" " .. table.concat(flags, " ")) or ""
  return " " .. pill("ArzonStPillCap", "ArzonStFile", file_icon(display, ft) .. safe_display .. suffix)
end

local function git_segment(compact)
  if compact then
    return ""
  end
  local status = vim.b.gitsigns_status_dict
  if not status or not status.head or status.head == "" then
    return ""
  end
  local safe_head = tostring(status.head):gsub("%%", "%%%%")
  local parts = { hl("ArzonStGit", " 󰊢 " .. safe_head) }
  if (status.added or 0) > 0 then
    table.insert(parts, hl("ArzonStGitAdd", " +" .. status.added))
  end
  if (status.changed or 0) > 0 then
    table.insert(parts, hl("ArzonStGitChange", " ~" .. status.changed))
  end
  if (status.removed or 0) > 0 then
    table.insert(parts, hl("ArzonStGitDelete", " -" .. status.removed))
  end
  return " " .. table.concat(parts, "")
end

local function diagnostics_segment()
  local counts = vim.diagnostic.count(0)
  local sev = vim.diagnostic.severity
  local parts = {}
  if (counts[sev.ERROR] or 0) > 0 then
    table.insert(parts, hl("ArzonStDiagError", "󰅚 " .. counts[sev.ERROR]))
  end
  if (counts[sev.WARN] or 0) > 0 then
    table.insert(parts, hl("ArzonStDiagWarn", "󰀪 " .. counts[sev.WARN]))
  end
  if (counts[sev.INFO] or 0) > 0 then
    table.insert(parts, hl("ArzonStDiagInfo", "󰋽 " .. counts[sev.INFO]))
  end
  if (counts[sev.HINT] or 0) > 0 then
    table.insert(parts, hl("ArzonStDiagHint", "󰌶 " .. counts[sev.HINT]))
  end
  if #parts == 0 then
    return ""
  end
  return table.concat(parts, " ") .. "  "
end

local function lsp_segment(compact)
  if compact then
    return ""
  end
  local clients = vim.lsp.get_clients({ bufnr = 0 })
  if #clients == 0 then
    return ""
  end
  local names = {}
  for _, c in ipairs(clients) do
    table.insert(names, c.name)
  end
  return hl("ArzonStLsp", "󰒋 " .. table.concat(names, ",")) .. "  "
end

local function right_segment(compact)
  local ft = vim.bo.filetype
  local ft_part = (not compact and ft ~= "" and ft ~= "snacks_dashboard") and (hl("ArzonStMuted", ft) .. "  ") or ""
  local pos_fmt = compact and "%l:%c" or "%l:%c · %p%%"
  local pos_pill = pill("ArzonStPillCap", "ArzonStPos", pos_fmt)
  return diagnostics_segment() .. lsp_segment(compact) .. ft_part .. pos_pill
end

function M.render()
  local compact = vim.o.columns < 90
  return table.concat({
    " ",
    mode_segment(compact),
    file_segment(compact),
    git_segment(compact),
    hl("StatusLine", "%="),
    right_segment(compact),
    hl("StatusLine", " "),
  })
end

function M.setup()
  vim.o.statusline = "%!v:lua.require'arzon.statusline'.render()"

  vim.api.nvim_create_autocmd({ "User", "DiagnosticChanged", "LspAttach", "LspDetach" }, {
    group = vim.api.nvim_create_augroup("ArzonStatusline", { clear = true }),
    callback = function(ev)
      if ev.event == "User" and ev.match ~= "ArzonThemeReloaded" and ev.match ~= "GitSignsUpdate" then
        return
      end
      pcall(vim.cmd, "redrawstatus")
    end,
  })
end

return M
