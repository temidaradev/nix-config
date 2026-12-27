-- Bootstrap NvChad/ui + base46 inside nvf.
-- Sets up the writable base46 highlight cache, ensures custom runtimepath
-- themes (like Steins;Gate) appear in `<leader>th`, compiles stale caches
-- automatically when the Nix config or desktop theme changes, and loads
-- NvChad's UI modules cleanly on Neovim 0.13+.

local M = {}

local cache_integrations = {
  "defaults",
  "statusline",
  "syntax",
  "treesitter",
  "devicons",
  "git",
  "lsp",
  "whichkey",
  "blankline",
  "blink",
  "telescope",
  "nvimtree",
  "tbline",
  "dap",
}

local function read_file(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local data = f:read("*a")
  f:close()
  return data
end

local function write_file(path, data)
  local f = io.open(path, "w")
  if f then
    f:write(data)
    f:close()
  end
end

local function patch_list_themes()
  local utils = require("nvchad.utils")
  if utils._nvf_patched_list_themes then
    return
  end
  utils._nvf_patched_list_themes = true

  local orig_list_themes = utils.list_themes
  utils.list_themes = function()
    local themes = orig_list_themes()
    local seen = {}
    for _, name in ipairs(themes) do
      seen[name] = true
    end

    for _, path in ipairs(vim.api.nvim_get_runtime_file("lua/themes/*.lua", true)) do
      local name = vim.fn.fnamemodify(path, ":t:r")
      if name ~= "" and not seen[name] then
        seen[name] = true
        table.insert(themes, 1, name)
      end
    end

    return themes
  end
end

-- Upstream nvchad.au creates a BufWritePost autocmd over
-- stdpath("config")/lua/**/*.lua, which is empty under nvf and errors on
-- Neovim 0.13 ("No non-empty patterns specified"), aborting colorify setup.
-- Provide a clean equivalent before require("nvchad") schedules nvchad.au.
local function register_nvchad_au()
  package.preload["nvchad.au"] = function()
    local autocmd = vim.api.nvim_create_autocmd
    local config = require("nvconfig")

    if config.nvdash.load_on_startup then
      local opening_file = vim.api.nvim_buf_get_name(0)
      local is_dir = vim.fn.isdirectory(opening_file) == 1
      local bufmodified = vim.api.nvim_get_option_value("modified", { buf = 0 })

      if not bufmodified and (is_dir or opening_file == "") then
        local current_buffer = vim.api.nvim_get_current_buf()
        require("nvchad.nvdash").open()
        if vim.api.nvim_buf_is_valid(current_buffer) then
          vim.api.nvim_buf_delete(current_buffer, { force = true, unload = false })
        end
      end
    end

    if config.lsp.signature then
      autocmd("LspAttach", {
        callback = function(args)
          vim.schedule(function()
            local client = vim.lsp.get_client_by_id(args.data.client_id)
            if client then
              local signatureProvider = client.server_capabilities.signatureHelpProvider
              if signatureProvider and signatureProvider.triggerCharacters then
                require("nvchad.lsp.signature").setup(client, args.buf)
              end
            end
          end)
        end,
      })
    end

    if config.colorify.enabled then
      require("nvchad.colorify").run()
    end

    return true
  end
end

function M.setup(config_stamp)
  local data_dir = vim.fn.stdpath("data")
  local cache_dir = data_dir .. "/base46_cache/"
  vim.g.base46_cache = cache_dir

  patch_list_themes()
  register_nvchad_au()

  local theme = require("nvconfig").base46.theme
  local stamp_file = cache_dir .. ".nvf_stamp"
  local expected_stamp = (config_stamp or "v1") .. ":" .. theme

  local needs_compile = not vim.uv.fs_stat(cache_dir .. "defaults")
    or not vim.uv.fs_stat(cache_dir .. "dap")
    or read_file(stamp_file) ~= expected_stamp

  if needs_compile then
    vim.fn.mkdir(cache_dir, "p")
    require("base46").compile()
    write_file(stamp_file, expected_stamp)
  end

  for _, name in ipairs(cache_integrations) do
    local path = cache_dir .. name
    if vim.uv.fs_stat(path) then
      dofile(path)
    end
  end

  if vim.uv.fs_stat(cache_dir .. "term") then
    dofile(cache_dir .. "term")
  end

  require("nvchad")
  require("nvchad.lsp").diagnostic_config()
end

return M
