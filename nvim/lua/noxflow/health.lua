-- :NoxHealth report for the NoxFlow Neovim configuration.
local M = {}

local function which(bin)
  local path = vim.fn.exepath(bin)
  if path == "" then
    return nil
  end
  return path
end

local function status(found)
  return found and "ok" or "missing"
end

local function js_debug_adapter()
  local candidates = {
    vim.env.NOX_JS_DEBUG_ADAPTER,
    which("dapDebugServer"),
    which("js-debug-adapter"),
    vim.fn.stdpath("data") .. "/js-debug/dapDebugServer.js",
    vim.fn.stdpath("data") .. "/js-debug/src/dapDebugServer.js",
  }
  for _, candidate in ipairs(candidates) do
    if candidate and candidate ~= "" and vim.fn.filereadable(candidate) == 1 then
      return candidate
    end
    if candidate and candidate ~= "" and vim.fn.executable(candidate) == 1 then
      return candidate
    end
  end
  return nil
end

function M.collect()
  local palette = require("noxflow.palette")
  local colors = palette.load(true)
  local lines = {
    "NoxFlow Neovim health",
    "",
    "theme",
    ("  colorscheme: %s"):format(vim.g.colors_name or "none"),
    ("  transparent: %s"):format(tostring(vim.g.noxflow_transparent ~= false)),
    ("  runtime palette: %s (%s)"):format(palette.path, palette.available() and "found" or "defaults"),
    ("  palette mode: %s / %s"):format(colors.mode, colors.variant),
    "",
    "treesitter parsers",
  }

  local parsers = {
    "bash",
    "css",
    "diff",
    "dockerfile",
    "gitcommit",
    "html",
    "javascript",
    "json",
    "lua",
    "markdown",
    "markdown_inline",
    "qmljs",
    "regex",
    "rust",
    "toml",
    "tsx",
    "typescript",
    "yaml",
  }
  local parser_dir = vim.fn.stdpath("data") .. "/site/parser"
  for _, parser in ipairs(parsers) do
    local file = parser_dir .. "/" .. parser .. ".so"
    local ok = vim.fn.filereadable(file) == 1
    if not ok then
      local loaded = pcall(vim.treesitter.language.add, parser)
      ok = loaded
    end
    table.insert(lines, ("  %-18s %s"):format(parser, status(ok)))
  end

  local qmlls = which("qmlls")
  if not qmlls and vim.fn.executable("/usr/lib/qt6/bin/qmlls") == 1 then
    qmlls = "/usr/lib/qt6/bin/qmlls"
  end

  lines[#lines + 1] = ""
  lines[#lines + 1] = "language servers"
  local servers = {
    { "qmlls", qmlls },
    { "pyright", which("pyright-langserver") or which("basedpyright-langserver") },
    { "ruff", which("ruff") },
    { "gopls", which("gopls") },
    { "lua_ls", which("lua-language-server") },
    { "bashls", which("bash-language-server") },
    { "dockerls", which("docker-langserver") },
    { "marksman", which("marksman") },
    { "yamlls", which("yaml-language-server") },
    { "ts_ls", which("typescript-language-server") },
  }
  for _, entry in ipairs(servers) do
    table.insert(lines, ("  %-18s %s"):format(entry[1], entry[2] or "missing"))
  end

  lines[#lines + 1] = ""
  lines[#lines + 1] = "formatters, debug and tools"
  local formatters = { "biome", "prettier", "prettierd", "rustfmt", "shfmt", "taplo" }
  for _, formatter in ipairs(formatters) do
    table.insert(lines, ("  %-18s %s"):format(formatter, which(formatter) or "missing"))
  end
  table.insert(lines, ("  %-18s %s"):format("js-debug", js_debug_adapter() or "missing (set NOX_JS_DEBUG_ADAPTER)"))
  table.insert(lines, ("  %-18s %s"):format("sops", which("sops") or "missing"))
  table.insert(lines, ("  %-18s %s"):format("wtype", which("wtype") or "missing"))

  local lazy_ok, lazy_config = pcall(require, "lazy.core.config")
  if lazy_ok then
    local total, missing = 0, 0
    for _, plugin in pairs(lazy_config.plugins) do
      total = total + 1
      if not plugin._.installed then
        missing = missing + 1
      end
    end
    table.insert(lines, "")
    table.insert(lines, "plugins")
    table.insert(lines, ("  lazy.nvim: %d loaded, %d not installed"):format(total, missing))
  end

  return lines
end

function M.show()
  local lines = M.collect()
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  width = math.min(math.max(width + 4, 44), vim.o.columns - 4)
  local height = math.min(#lines, vim.o.lines - 6)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "noxhealth"
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = math.max(math.floor((vim.o.lines - height) / 2) - 2, 0),
    col = math.max(math.floor((vim.o.columns - width) / 2), 0),
    border = "rounded",
    title = " NoxHealth ",
    title_pos = "center",
    style = "minimal",
  })
  vim.keymap.set("n", "q", function()
    pcall(vim.api.nvim_win_close, win, true)
  end, { buffer = buf, silent = true, desc = "Close NoxHealth" })
  vim.keymap.set("n", "<Esc>", function()
    pcall(vim.api.nvim_win_close, win, true)
  end, { buffer = buf, silent = true, desc = "Close NoxHealth" })
end

vim.api.nvim_create_user_command("NoxHealth", function()
  M.show()
end, { desc = "NoxFlow Neovim health report" })

return M
