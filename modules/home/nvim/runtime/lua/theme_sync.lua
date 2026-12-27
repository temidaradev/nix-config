-- Follow the desktop theme (`shell-theme`): steinsgate <-> gruvbox.
-- Watches ~/.local/state/quickshell for the theme file being replaced, so
-- open Neovim sessions switch base46 + NvChad UI live.

local M = {}
local dir = (os.getenv("XDG_STATE_HOME") or ((os.getenv("HOME") or "") .. "/.local/state")) .. "/quickshell"
local file = dir .. "/theme"

local function read_theme()
  local f = io.open(file, "r")
  if not f then
    return "gruvbox"
  end
  local t = (f:read("*a") or ""):gsub("%s+", "")
  f:close()
  return t == "steinsgate" and "steinsgate" or "gruvbox"
end

local current

function M.apply()
  local target = read_theme()
  if target == current then
    return
  end
  current = target

  local nvconfig = require("nvconfig")
  if nvconfig.base46.theme == target then
    return
  end

  require("nvchad.themes.utils").reload_theme(target)

  local term_cache = (vim.g.base46_cache or "") .. "term"
  if vim.uv.fs_stat(term_cache) then
    dofile(term_cache)
  end

  local stamp_file = (vim.g.base46_cache or "") .. ".nvf_stamp"
  local f = io.open(stamp_file, "r")
  if f then
    local stamp = f:read("*a") or ""
    f:close()
    local prefix = stamp:match("^(.*):[^:]*$")
    if prefix then
      local w = io.open(stamp_file, "w")
      if w then
        w:write(prefix .. ":" .. target)
        w:close()
      end
    end
  end
end

function M.setup()
  current = require("nvconfig").base46.theme
  vim.fn.mkdir(dir, "p")
  M.apply()

  local w = vim.uv.new_fs_event()
  if w then
    w:start(
      dir,
      {},
      vim.schedule_wrap(function(_, name)
        if name == nil or name == "theme" then
          M.apply()
        end
      end)
    )
  end
end

return M
