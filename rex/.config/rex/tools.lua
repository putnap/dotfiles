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

-- What a click beside it closes, while it runs itself: over lazygit an editor may be open, or a push under way.
local GOES = { lazygit = true, ["gh-dash"] = true, fzf = true }

local function goes(block)
  local runs = tree.ask(block, "process").foreground
  return runs ~= nil and GOES[runs.name] == true
end

-- For the plugin. had_focus: { [a tool's block] = true } once it had it, as it opens without. windows: server.lua's.
function M.follow_focus(had_focus, windows)
  for _, window in ipairs(windows) do
    if window.tool and window.focused == window.tool then had_focus[window.tool] = true
    elseif window.tool and had_focus[window.tool] and goes(window.tool) then
      rex.call("block.close", { session_id = window.session, block_id = window.tool })
    end
  end
end

-- The pages agents left in ~/artifacts on this Mac, newest first.
function M.artifacts(ctx)
  M.open(ctx, { shell = "none", command = { "/bin/bash", tree.FOLDER .. "/popup.sh", "artifacts" } })
end

return M
