-- What each terminal says of itself: its title, state, folder, size, ports, and how its chat is brought back. It is
-- asked once, when first seen, and then listened to: asking a far machine takes a round trip a question, too slow to
-- repeat for every chat.
local names = require("tree.names")
local tabs = require("tree.tabs")
local agents = require("tree.agents")

local M = {}

local NOTHING = { title = "", folder = "", tab_requests = {}, pixels = 0, ports = {} }

-- said: { block = what it said }. stale: { block = true } to ask again. asking: { block = true } while it is asked.
function M.new()
  return { said = {}, stale = {}, asking = {} }
end

-- Claude puts a spinner before its title; the tree draws its own.
local function without_mark(title)
  return (title:gsub("^[\128-\255]+%s+", ""))
end

-- The program's own status, not its helpers'.
local function root_record(status)
  for _, record in ipairs(status.records or {}) do
    if not record.id or record.id == "" then return record end
  end
  return {}
end

-- The command that brings its agent back once it ended.
local function resume_in(records)
  for _, record in ipairs(records or {}) do
    if record.chosen and record.command then return record.command end
  end
  return nil
end

-- { { port, program } }, each port once. An agent listens for its editor, which is no server of yours.
local function servers_in(answer)
  local process_of, servers, seen = {}, {}, {}
  for _, process in ipairs(answer.processes or {}) do process_of[process.pid] = process end
  for _, port in ipairs(answer.ports or {}) do
    local process = process_of[port.pid] or { name = "" }
    if not seen[port.port] and not agents.is_agent(process) then
      seen[port.port] = true
      servers[#servers + 1] = { port = port.port, program = (process.script or process.name):match("[^/]*$") }
    end
  end
  return servers
end

-- What the tree shows of it follows from what it said: its title, its running program and its own report.
local function conclude(said)
  said.title = without_mark(said.full_title)
  said.program = said.running.name
  said.state = agents.state(said.report.state, said.running, said.full_title)
  said.reason = said.state == "blocked" and agents.reason(said.report.kind, said.report.msg) or nil
  said.message = said.report.msg
end

local function ask(block)
  local terminal = rex.block(block)
  local process, status = terminal:process{} or {}, terminal:program_status{} or {}
  local running = process.foreground or {}
  local said = {
    full_title = (terminal:title{} or {}).title or "", running = running, report = root_record(status),
    folder = running.cwd or process.home or "", tab_requests = tabs.requests_in(status.records),
    pixels = names.pixels(terminal:size{} or {}), ports = servers_in(terminal:ports{} or {}),
    resume = resume_in((terminal:program_resume_records{} or {}).records),
  }
  conclude(said)
  return said
end

-- One whose machine is away keeps what it last said, and is asked again once the machine is back.
function M.from(heard, block, reachable)
  if not reachable then
    heard.stale[block] = true
  elseif not heard.said[block] or heard.stale[block] then
    heard.stale[block], heard.asking[block] = nil, true
    heard.said[block] = ask(block)
    heard.asking[block] = nil
  end
  return heard.said[block] or NOTHING
end

-- changed() is called when the tree would look different. note(said, event) answers whether it does.
function M.listen(heard, changed)
  local function on(name, note)
    rex.on("terminal." .. name, function(_, event)
      local said = heard.said[event.block_id]
      -- An answer on its way may be older than this.
      if heard.asking[event.block_id] then heard.stale[event.block_id] = true end
      if said and note(said, event) then changed() end
    end)
  end

  on("title_changed", function(said, event)
    local title, state = said.title, said.state
    said.full_title = event.title or ""
    conclude(said)
    return said.title ~= title or said.state ~= state
  end)
  on("program_status_changed", function(said, event)
    if event.id and event.id ~= "" then
      local requests = tabs.requests_in{ { id = event.id } }
      if #requests > 0 then said.tab_requests = requests end
      return #requests > 0
    end
    local state, reason = said.state, said.reason
    said.report = event.record
    conclude(said)
    return said.state ~= state or said.reason ~= reason
  end)
  on("process_changed", function(said, event)
    local running = event.foreground
    if not running then return false end
    local folder, state = said.folder, said.state
    said.folder, said.running = running.cwd or said.folder, running
    conclude(said)
    return said.folder ~= folder or said.state ~= state
  end)
  on("size_changed", function(said, event)
    said.pixels = names.pixels(event)
    return true
  end)
  on("ports_changed", function(said, event)
    said.ports = servers_in(event)
    return true
  end)
  -- The event leaves the commands out, as they can hold secrets.
  on("program_resume_changed", function(_, event)
    heard.stale[event.block_id] = true
    return true
  end)
  on("program_status_removed", function(_, event)
    if event.id and event.id ~= "" then return false end
    heard.stale[event.block_id] = true
    return true
  end)
  rex.on("block_closed", function(_, event) heard.said[event.block_id] = nil end)
end

return M
