local function desktop_theme()
  local state_home = os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or "") .. "/.local/state")
  local f = io.open(state_home .. "/quickshell/theme", "r")
  if not f then
    return "gruvbox"
  end
  local t = (f:read("*a") or ""):gsub("%s+", "")
  f:close()
  return t == "steinsgate" and "steinsgate" or "gruvbox"
end

---@type ChadrcConfig
local M = {}

M.base46 = {
  theme = desktop_theme(),
  theme_toggle = { "gruvbox", "steinsgate" },
  integrations = { "dap" },

  hl_override = {
    Comment = { italic = true },
    ["@comment"] = { italic = true },
  },
}

M.ui = {
  cmp = {
    icons_left = false,
    style = "default",
    format_colors = { lsp = true, icon = "󱓻" },
  },

  telescope = {
    style = "borderless",
  },

  statusline = {
    enabled = true,
    theme = "default",
    separator_style = "default",
  },

  tabufline = {
    enabled = true,
    lazyload = false,
    treeOffsetFt = "NvimTree",
    order = { "treeOffset", "buffers", "tabs", "btns" },
  },
}

M.nvdash = {
  load_on_startup = true,

  buttons = {
    { txt = "  Find File", keys = "ff", cmd = "Telescope find_files" },
    { txt = "  Recent Files", keys = "fo", cmd = "Telescope oldfiles" },
    { txt = "󰈭  Find Word", keys = "fw", cmd = "Telescope live_grep" },
    { txt = "󱥚  Themes", keys = "th", cmd = ":lua require('nvchad.themes').open()" },
    { txt = "  Mappings", keys = "ch", cmd = "NvCheatsheet" },

    { txt = "─", hl = "NvDashFooter", no_gap = true, rep = true },

    {
      txt = function()
        local v = vim.version()
        local theme = require("nvconfig").base46.theme
        return string.format("  Neovim %d.%d.%d  ·  theme: %s", v.major, v.minor, v.patch, theme)
      end,
      hl = "NvDashFooter",
      no_gap = true,
      content = "fit",
    },

    { txt = "─", hl = "NvDashFooter", no_gap = true, rep = true },
  },
}

M.term = {
  startinsert = true,
  base46_colors = true,
  winopts = { number = false, relativenumber = false },
  sizes = { sp = 0.3, vsp = 0.4, ["bo sp"] = 0.3, ["bo vsp"] = 0.4 },
  float = {
    relative = "editor",
    row = 0.15,
    col = 0.15,
    width = 0.7,
    height = 0.65,
    border = "single",
  },
}

M.lsp = {
  signature = true,
}

M.colorify = {
  enabled = true,
  mode = "virtual",
  virt_text = "󱓻 ",
  highlight = { hex = true, lspvars = true },
}

return M
