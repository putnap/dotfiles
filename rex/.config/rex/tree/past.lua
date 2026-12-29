-- The agent sessions Atuin captured on every machine, those that never ran in Rex too (past.sh): one goes on, or a fork of
-- it, as a chat of the project you are in.
local actions = require("tree.actions")
local background = require("tree.background")
local chats = require("tree.chats")
local git = require("tree.git")
local popup = require("tree.popup")

local M = {}

local LARGE = { 0.1, 0.1, 0.8, 0.75 }

-- Atuin's own id of a machine. A login shell finds it where mise has it.
local ASK_ID = { "sh", "-lc", "atuin info | sed -n 's/^host id: //p'; echo ." }
local ANSWERS_WITHIN = 10

-- machine_of: { [atuin's id] = a machine, as server.lua tells it }.
function M.new()
  return { machine_of = {} }
end

local function is_known(past, machine)
  for _, known in pairs(past.machine_of) do
    if known.label == machine.label then return true end
  end
  return false
end

-- Those that didn't answer before are asked again.
function M.ask_machines(shared)
  for _, machine in ipairs(shared.machines) do
    if not is_known(shared.past, machine) then
      background.ask(shared.underway, background.on(machine, ASK_ID), ANSWERS_WITHIN, function(text)
        local id = text:match("%x+")
        if id then shared.past.machine_of[id] = machine end
      end)
    end
  end
end

local function lines_of_machines(past)
  local lines = {}
  for id, machine in pairs(past.machine_of) do lines[#lines + 1] = id .. "\t" .. machine.label end
  return table.concat(lines, "\n")
end

local function repository_of(shared, terminal)
  local checkout = git.of(shared.git, terminal)
  return checkout and checkout.main or (terminal.folder:gsub(" %(deleted%)$", ""))
end

local function chat_that_runs(shared, session)
  for _, terminal in ipairs(shared.terminals) do
    if chats.session_of(terminal) == session then return terminal end
  end
  return nil
end

-- Where it ran, else where you are. Atuin fetches what the machine lacks; without its folder it starts at home.
local function start(shared, window, terminal, session, command)
  local machine = shared.past.machine_of[session.machine] or terminal
  actions.start(shared, window, terminal.project, { host = machine.host, cwd = session.folder, command = command })
end

-- terminal: the one in focus. on_running(terminal): for a session to resume that runs in Rex already.
function M.open(shared, window, terminal, on_running)
  M.ask_machines(shared)
  popup.ask(shared.popup, window, { "pick", repository_of(shared, terminal), lines_of_machines(shared.past), script = "past.sh", bounds = LARGE }, function(answer)
    local how, thread, id, machine, folder = answer:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t(.*)$")
    local session = { machine = machine, folder = folder }
    if how == "fork" then return start(shared, window, terminal, session, { "atuin", "threads", "resume", thread, "--fork" }) end
    local running = chat_that_runs(shared, id)
    if running then return on_running(running) end
    start(shared, window, terminal, session, { "atuin", "threads", "resume", thread })
  end)
end

return M
