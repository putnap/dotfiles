-- Servers that run detached from any terminal: Rex tells only of those inside one. Each machine is asked for all that listen
-- (ports.sh). One is the chat's that started it, else that of every chat that works in its checkout, as in herdr.
local names = require("tree.names")
local background = require("tree.background")
local agents = require("tree.agents")
local git = require("tree.git")
local rows = require("tree.rows")
local work = require("tree.work")

local M = {}

local SCRIPT = names.text_of(names.FOLDER .. "/ports.sh")
local ASKED_EVERY, GIVE_UP_AFTER = 60, 30

-- listed: { machine = { { port, program, folder, block } } }, as last told. underway: background.lua's.
function M.new()
  return { listed = {}, asked_at = {}, underway = background.new() }
end

-- An agent listens for its editor, which is no server of yours.
local function servers_in(text)
  local servers = {}
  for port, program, folder, block in text:gmatch("(%d+)\t([^\t\n]*)\t([^\t\n]*)\t([^\t\n]*)\n") do
    if not agents.is_agent{ name = program } then servers[#servers + 1] = { port = tonumber(port), program = program, folder = folder, block = block } end
  end
  return servers
end

local function on_machine(terminals, label)
  local found = {}
  for _, terminal in ipairs(terminals) do
    if terminal.machine == label and terminal.reachable then found[#found + 1] = terminal end
  end
  return found
end

-- Asks the machines that have terminals, when it is due. The answers come later (take_answers).
function M.ask(servers, terminals, machines)
  for _, machine in ipairs(machines) do
    local asked_at = servers.asked_at[machine.label]
    local is_due = not asked_at or rex.time.now() - asked_at >= ASKED_EVERY
    if is_due and #on_machine(terminals, machine.label) > 0 then
      servers.asked_at[machine.label] = rex.time.now()
      background.ask(servers.underway, background.on(machine, { "sh", "-c", SCRIPT }), GIVE_UP_AFTER, function(text) servers.listed[machine.label] = servers_in(text) end)
    end
  end
end

function M.take_answers(servers)
  return background.take_answers(servers.underway)
end

-- { [checkout] = the chats that work in it }
local function chats_by_checkout(shared, terminals)
  local chats_in = {}
  local function add(checkout, chat)
    chats_in[checkout.top] = chats_in[checkout.top] or {}
    table.insert(chats_in[checkout.top], chat)
  end
  for _, terminal in ipairs(terminals) do
    if rows.group(terminal) ~= "shell" then
      local own = git.of(shared.git, terminal)
      if own then add(own, terminal) end
      for _, worktree in ipairs(work.worktrees(shared, terminal)) do
        if not own or worktree.checkout.top ~= own.top then add(worktree.checkout, terminal) end
      end
    end
  end
  return chats_in
end

-- The deepest, as a worktree can be inside its repository.
local function checkout_of(folder, chats_in)
  local deepest = ""
  for checkout in pairs(chats_in) do
    if #checkout > #deepest and (folder .. "/"):sub(1, #checkout + 1) == checkout .. "/" then deepest = checkout end
  end
  return deepest
end

local function owners_of(server, terminals, chats_in)
  for _, terminal in ipairs(terminals) do
    if terminal.block == server.block then return { terminal } end
  end
  return chats_in[checkout_of(server.folder, chats_in)] or {}
end

local function known_ports(terminals)
  local known = {}
  for _, terminal in ipairs(terminals) do
    for _, server in ipairs(terminal.ports) do known[server.port] = true end
  end
  return known
end

-- To the ports of terminals just read (server.lua).
function M.add(shared, terminals)
  for label, listed in pairs(shared.servers.listed) do
    local here = on_machine(terminals, label)
    local known, chats_in = known_ports(here), chats_by_checkout(shared, here)
    for _, server in ipairs(listed) do
      for _, terminal in ipairs(known[server.port] and {} or owners_of(server, here, chats_in)) do
        -- A new list: the old one is what the terminal itself said.
        terminal.ports = table.move(terminal.ports, 1, #terminal.ports, 1, {})
        table.insert(terminal.ports, { port = server.port, program = server.program })
      end
    end
  end
end

return M
