-- Linear: herdr-app's hub (mods/linear-hub) in a floating pane, and a chat's issue beside it, both drawn by linear/main.js.
-- The hub reads what is open here from a file, and says what is to be done here as its answer.
local names = require("tree.names")
local rows = require("tree.rows")
local git = require("tree.git")
local popup = require("tree.popup")
local store = require("tree.store")
local actions = require("tree.actions")

local M = {}

-- As large as herdr's.
local NEARLY_ALL = { 0.09, 0.09, 0.82, 0.82 }
local START = "../linear/start.sh"
local WORLD = store.FOLDER .. "/open.json"

local function as_the_hub_reads(shared, terminal)
  local checkout, group = git.of(shared.git, terminal) or {}, rows.group(terminal)
  return {
    block = terminal.block, window = terminal.window, session = terminal.session, project = terminal.project,
    machine = terminal.machine, folder = terminal.folder, main = checkout.main, branch = checkout.branch,
    status = group ~= "shell" and group or nil,
  }
end

local written

-- Keeps the file current, while a hub is open too.
function M.write_world(shared)
  local machines, terminals = {}, {}
  for i, machine in ipairs(shared.machines) do machines[i] = { label = machine.label, ssh = machine.ssh } end
  for i, terminal in ipairs(shared.terminals) do terminals[i] = as_the_hub_reads(shared, terminal) end
  local text = rex.json.encode({ machines = machines, terminals = terminals })
  if text ~= written and store.write(WORLD, text) then written = text end
end

-- What linear/host.js asks for.
local DOES = {
  go_to = function(shared, window, asked)
    local terminal = shared.terminal_named(asked.block)
    if terminal then actions.go_to(shared, window, terminal) end
  end,
  -- Its command sets the worktree up itself.
  start = function(shared, window, asked)
    actions.open_worktree(shared, window, asked.project, { machine = asked.machine, folder = asked.folder, setup = "" }, asked.command)
  end,
  remove_worktree = function(shared, window, asked)
    local terminal = shared.terminal_named(asked.block)
    if terminal then actions.remove_worktree(shared, window, terminal) end
  end,
}

function M.open(shared, window, terminal)
  popup.ask(shared.popup, window, { "hub", WORLD, terminal.block, script = START, bounds = NEARLY_ALL }, function(answer)
    for _, asked in ipairs(rex.json.decode(answer)) do DOES[asked.does](shared, window, asked) end
  end)
end

local beside = {} -- { block of an issue's pane = its session }

function M.open_beside(terminal)
  local made, problem = rex.session.new_split{
    session_id = terminal.session, anchor_id = terminal.block, direction = "horizontal", side = "after", focus = true,
    layout = { block = { flavor = names.SHELL, options = { shell = "none", command = { "/bin/bash", names.FOLDER .. "/" .. START, "context", "/dev/null", WORLD, terminal.block } } } },
  }
  if problem then rex.log("warn", "tree: could not show the issue: " .. problem) return end
  beside[made.block_ids[1]] = terminal.session
  rex.session.disown_block{ session_id = terminal.session, block_ids = made.block_ids }
end

-- Rex keeps a pane whose program ended within half a second, as q pressed at once does.
function M.listen()
  rex.on("terminal.child_exited", function(_, event)
    local session = beside[event.block_id]
    if not session then return end
    beside[event.block_id] = nil
    rex.call("block.close", { session_id = session, block_id = event.block_id })
  end)
end

return M
