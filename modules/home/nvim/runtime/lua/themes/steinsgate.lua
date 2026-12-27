-- Steins;Gate base46 theme: nixie amber on lab black.
-- Selected automatically by lua/theme_sync.lua when `shell-theme` is in Steins;Gate mode,
-- and also selectable from `<leader>th`.

local M = {}

M.base_30 = {
  white = "#ffdcae",
  darker_black = "#070402",
  black = "#0c0805",
  black2 = "#160e08",
  one_bg = "#1f150c",
  one_bg2 = "#2a1c10",
  one_bg3 = "#3a2410",
  grey = "#5a4330",
  grey_fg = "#8a6f52",
  grey_fg2 = "#967a5a",
  light_grey = "#a88760",
  red = "#e8452c",
  baby_pink = "#ff6a3d",
  pink = "#d48aa0",
  line = "#332010",
  green = "#8fb359",
  vibrant_green = "#b5d77a",
  nord_blue = "#93b3c9",
  blue = "#7fa3bf",
  yellow = "#ffcc4d",
  sun = "#ffc35c",
  purple = "#d48aa0",
  dark_purple = "#b3687a",
  teal = "#7fbfb1",
  orange = "#ff9e2c",
  cyan = "#93c9bf",
  lavender = "#93b3c9",
  statusline_bg = "#160e08",
  lightbg = "#2a1c10",
  pmenu_bg = "#ff9e2c",
  folder_bg = "#ffb35c",
}

M.base_16 = {
  base00 = "#0c0805",
  base01 = "#160e08",
  base02 = "#2a1c10",
  base03 = "#5a4330",
  base04 = "#a88760",
  base05 = "#ffdcae",
  base06 = "#f2d3a6",
  base07 = "#fff0d6",
  base08 = "#7fa3bf", -- fields / properties / identifiers
  base09 = "#d48aa0", -- constants / numbers / booleans
  base0A = "#ffcc4d", -- types / classes
  base0B = "#8fb359", -- strings
  base0C = "#7fbfb1", -- macros / modules / preproc
  base0D = "#ffb35c", -- functions
  base0E = "#e8452c", -- keywords / statements
  base0F = "#ff9e2c", -- operators / special
}

M.type = "dark"

M.polish_hl = {
  defaults = {
    CursorLine = { bg = M.base_30.black2 },
    CursorLineNr = { fg = M.base_30.orange, bold = true },
    Visual = { bg = M.base_30.one_bg3 },
    FloatBorder = { fg = M.base_30.one_bg3, bg = M.base_30.darker_black },
    FloatTitle = { fg = M.base_30.black, bg = M.base_30.orange, bold = true },
    NvDashAscii = { fg = M.base_30.orange },
    NvDashFooter = { fg = M.base_30.light_grey },
    Search = { fg = M.base_30.black, bg = M.base_30.sun },
    IncSearch = { fg = M.base_30.black, bg = M.base_30.orange },
  },

  statusline = {
    St_NormalMode = { bg = M.base_30.orange, fg = M.base_30.black, bold = true },
    St_NormalModeSep = { fg = M.base_30.orange, bg = M.base_30.grey },
    St_InsertMode = { bg = M.base_30.green, fg = M.base_30.black, bold = true },
    St_InsertModeSep = { fg = M.base_30.green, bg = M.base_30.grey },
    St_VisualMode = { bg = M.base_30.pink, fg = M.base_30.black, bold = true },
    St_VisualModeSep = { fg = M.base_30.pink, bg = M.base_30.grey },
    St_CommandMode = { bg = M.base_30.yellow, fg = M.base_30.black, bold = true },
    St_CommandModeSep = { fg = M.base_30.yellow, bg = M.base_30.grey },
    St_ReplaceMode = { bg = M.base_30.red, fg = M.base_30.black, bold = true },
    St_ReplaceModeSep = { fg = M.base_30.red, bg = M.base_30.grey },
    St_cwd_icon = { bg = M.base_30.orange, fg = M.base_30.black },
    St_cwd_sep = { fg = M.base_30.orange, bg = M.base_30.statusline_bg },
    St_pos_icon = { bg = M.base_30.yellow, fg = M.base_30.black },
    St_pos_sep = { fg = M.base_30.yellow, bg = M.base_30.lightbg },
    St_pos_text = { fg = M.base_30.yellow, bg = M.base_30.lightbg },
  },

  telescope = {
    TelescopePromptTitle = { fg = M.base_30.black, bg = M.base_30.orange, bold = true },
    TelescopePreviewTitle = { fg = M.base_30.black, bg = M.base_30.green, bold = true },
    TelescopePromptPrefix = { fg = M.base_30.orange, bg = M.base_30.black2 },
    TelescopeMatching = { fg = M.base_30.orange, bg = M.base_30.one_bg2, bold = true },
  },

  syntax = {
    Comment = { fg = M.base_30.grey_fg, italic = true },
    Operator = { fg = M.base_30.orange },
    Function = { fg = M.base_16.base0D },
    Type = { fg = M.base_30.yellow },
  },

  treesitter = {
    ["@comment"] = { fg = M.base_30.grey_fg, italic = true },
    ["@variable"] = { fg = M.base_30.white },
    ["@variable.parameter"] = { fg = M.base_16.base06 },
    ["@variable.member"] = { fg = M.base_30.blue },
    ["@property"] = { fg = M.base_30.blue },
    ["@operator"] = { fg = M.base_30.orange },
    ["@function.builtin"] = { fg = M.base_30.orange },
    ["@module"] = { fg = M.base_30.teal },
    ["@attribute"] = { fg = M.base_30.teal },
  },
}

M = require("base46").override_theme(M, "steinsgate")

return M
