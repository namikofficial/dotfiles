-- Toggle AI coding agents in a persistent right-hand side pane.
local M = {}

local function project_root()
  return require("noxflow.utils").buf_root(0)
end

function M.toggle(command)
  if vim.fn.executable(command) ~= 1 then
    Snacks.notify.warn("Agent command not found: " .. command)
    return
  end
  local cwd = project_root()
  return Snacks.terminal.toggle(command, {
    cwd = cwd,
    id = command .. ":" .. cwd,
    win = {
      position = "right",
      width = 0.38,
      height = 0,
      style = "split",
      wo = { winhighlight = "Normal:Normal,NormalNC:NormalNC" },
    },
  })
end

function M.omp()
  return M.toggle("omp")
end

function M.opencode()
  return M.toggle("opencode")
end

function M.codex()
  return M.toggle("codex")
end

return M
