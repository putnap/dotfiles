-- Meets what chats ask with rex-tab (agents/.local/bin/rex-tab): a session of its own in the chat's project, on the
-- chat's machine or another, or a report to the chat that asked for this one (reports.lua). A status record names only
-- the request and the machine: the command, or the report, is in a file there.
local names = require("tree.names")
local background = require("tree.background")
local popup = require("tree.popup")
local reports = require("tree.reports")

local M = {}

local KINDS = { ["open-tab"] = true, report = true }

-- { { id, kind, on = the machine asked for, nil for the chat's own } }. Any other text in a record is no request.
function M.requests_in(records)
  local requests = {}
  for _, record in ipairs(records or {}) do
    local kind, id, on = (record.id or ""):match("^([%l-]+)/(%x+)/?([%w_.-]*)$")
    if KINDS[kind] and #id == 32 then requests[#requests + 1] = { id = id, kind = kind, on = on ~= "" and on or nil } end
  end
  return requests
end

local REX_TAB = 'exec "$HOME/.local/bin/rex-tab" '

-- Answers its terminal's block, or nil and why there is none.
local function create(shared, terminal, started, share)
  local session, problem = rex.session.create{ label = terminal.project, initial_windows = { { layout = names.beside_sidebar(started, share) } } }
  if problem then
    rex.log("warn", "tree: could not start what " .. terminal.title .. " asked for: " .. problem)
    return nil, problem
  end
  local block = names.first_terminal(session.session_id)
  reports.remember(shared.store, block, terminal.block)
  return block, nil
end

-- On its own machine rex-tab becomes the command itself, and tells its block as that machine knows it.
local function start_there(shared, terminal, request, share)
  create(shared, terminal, { host = terminal.host, command = { "sh", "-c", REX_TAB .. "--begin " .. request.id } }, share)
end

-- What a chat calls the Mac: "local" would be its own machine to it.
local MAC = "mac"

local function machine_called(machines, name)
  for _, machine in ipairs(machines) do
    if (machine.label == "local" and MAC or machine.label) == name then return machine end
  end
  return nil
end

local function machine_of(shared, terminal)
  return machine_called(shared.machines, terminal.machine == "local" and MAC or terminal.machine)
end

local function answer(shared, terminal, id, text)
  background.start(background.on(machine_of(shared, terminal), { "sh", "-c", REX_TAB .. '--answer "$1" "$2"', "sh", id, text }), 10, "/dev/null")
end

local function names_of(machines)
  local known = {}
  for i, machine in ipairs(machines) do known[i] = machine.label == "local" and MAC or machine.label end
  return table.concat(known, ", ")
end

-- text: what rex-tab --show prints.
local function command_in(text)
  local words = {}
  for line in text:gmatch("(%x*)\n") do
    words[#words + 1] = line:gsub("%x%x", function(byte) return string.char(tonumber(byte, 16)) end)
  end
  local name, folder = table.remove(words, 1), table.remove(words, 1)
  return { name = name, folder = folder, words = words }
end

-- Its title, its folder, and the chat that asked, then the command. Without the folder a shell shows what went wrong.
local BEGIN = [[printf '\033]0;%s\007' "$1"; cd "$HOME"; [ -z "$2" ] || cd "$2" || exec "$SHELL"; export REX_ASKED_BY="$3"; shift 3; exec "$@"]]

local function start_elsewhere(shared, terminal, request, machine, command, share)
  local words = { "sh", "-c", BEGIN, "sh", command.name, command.folder, terminal.block }
  for _, word in ipairs(command.words) do words[#words + 1] = word end
  local block, problem = create(shared, terminal, { host = machine.host, command = words }, share)
  answer(shared, terminal, request.id, block or "Rex could not start it: " .. problem)
end

-- Less than rex-tab waits.
local ALLOWED_WITHIN = 100

local function window_of(shared, terminal)
  for _, window in ipairs(shared.windows) do
    if window.id == terminal.window then return window end
  end
  return nil
end

-- In the chat's own tab, so that it takes no key typed in another; a notification tells of it.
local function ask_to_allow(shared, terminal, request, command, on_allowed)
  local asked_at = rex.time.now()
  local title = terminal.title .. " wants to run this on " .. request.on
  background.notify(title, command.name)
  local question = { "allow", title, command.folder, bounds = { 0.15, 0.15, 0.7, 0.7 } }
  for _, word in ipairs(command.words) do question[#question + 1] = word end
  popup.ask(shared.popup, window_of(shared, terminal), question, function(said)
    if said ~= "yes" then return answer(shared, terminal, request.id, "you were not allowed to start this on " .. request.on) end
    if rex.time.now() - asked_at > ALLOWED_WITHIN then return background.notify("Too late", terminal.title .. " no longer waits for it") end
    on_allowed()
  end)
end

-- The Mac runs what it likes on every machine already. The other way round would let one machine into all others.
local function needs_leave(terminal, machine)
  return terminal.machine ~= "local" and terminal.machine ~= machine.label
end

-- What rex-tab was asked waits in a file on the chat's machine. on_shown(command)
local function read_request(shared, terminal, request, on_shown)
  local show = background.on(machine_of(shared, terminal), { "sh", "-c", REX_TAB .. "--show " .. request.id })
  background.ask(shared.underway, show, 15, function(text) on_shown(command_in(text)) end)
end

local function start_elsewhere_if_allowed(shared, terminal, request, share)
  local machine = machine_called(shared.machines, request.on)
  if not machine then
    return answer(shared, terminal, request.id, "Rex knows no machine " .. request.on .. ", only " .. names_of(shared.machines))
  end
  read_request(shared, terminal, request, function(command)
    local function start() start_elsewhere(shared, terminal, request, machine, command, share) end
    if not needs_leave(terminal, machine) then start()
    -- Another question is open: this one is met again at the next read.
    elseif shared.popup.open then shared.opened[request.id] = nil
    else ask_to_allow(shared, terminal, request, command, start) end
  end)
end

local function open_tab(shared, terminal, request, share)
  if request.on then start_elsewhere_if_allowed(shared, terminal, request, share) else start_there(shared, terminal, request, share) end
end

local function take_report(shared, terminal, request)
  read_request(shared, terminal, request, function(report)
    answer(shared, terminal, request.id, reports.take(shared, terminal, report.words[1] or ""))
  end)
end

local MEET = { ["open-tab"] = open_tab, report = take_report }

-- shared.opened: { id = true } of the requests met, which stay in the records until rex-tab sees its tab.
-- share: the tree's of the new tabs.
function M.open_requested(shared, share)
  for _, terminal in ipairs(shared.terminals) do
    for _, request in ipairs(terminal.tab_requests) do
      if not shared.opened[request.id] then
        shared.opened[request.id] = true
        MEET[request.kind](shared, terminal, request, share)
      end
    end
  end
end

return M
