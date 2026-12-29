-- Programs that open over the tab and go when they end: lazygit, the GitHub dashboard, the agents' pages.
local tree = require("tree.names")

local M = {}

local NEARLY_ALL = { 0.05, 0.05, 0.9, 0.9 }

-- terminal: { host, cwd, command, shell }: shell = "none" runs it as it is, else the machine's login shell finds it.
function M.open(ctx, terminal)
  local options = { cwd = terminal.cwd, command = terminal.command, shell = terminal.shell }
  local made, problem = rex.session.new_layer{
    session_id = ctx.session_id, bounds = NEARLY_ALL, focus = true,
    layout = { block = { flavor = tree.SHELL, label = tree.TOOL, host = terminal.host, options = options } },
  }
  if problem then error(problem, 0) end
  rex.session.disown_block{ session_id = ctx.session_id, block_ids = made.block_ids }
end

-- The pages agents left in ~/artifacts on this Mac, newest first.
function M.artifacts(ctx)
  M.open(ctx, { shell = "none", command = { "/bin/bash", tree.FOLDER .. "/popup.sh", "artifacts" } })
end

return M
