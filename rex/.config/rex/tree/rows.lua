-- The tree's rows, top to bottom: each project (sessions of one name), one open at a time, its chats grouped by state,
-- its shells and the chats that ended; last, the chats in no project. Below them, the inbox.
local M = {}

-- The chats of the project of this name are listed as in none.
M.NO_PROJECT = "No project"

-- Most urgent first, as herdr's sidebar.
local STATES = {
  { "blocked", "Needs input" },
  { "working", "Working" },
  { "done", "Ready for review" },
  { "idle", "Idle" },
  { "shell", "Shells" },
}
local FOLDED_AT_FIRST = { shell = true, ended = true }
-- An agent that failed waits on you as one that asks does.
local GROUP_OF = { blocked = "blocked", error = "blocked", working = "working", done = "done", idle = "idle" }

function M.group(terminal)
  return GROUP_OF[terminal.state] or "shell"
end

local function in_group(terminals, group)
  local inside = {}
  for _, terminal in ipairs(terminals) do
    if M.group(terminal) == group then inside[#inside + 1] = terminal end
  end
  return inside
end

-- What waits for you, else what works.
local function most_urgent(terminals)
  for _, group in ipairs({ "blocked", "done", "working" }) do
    local count = #in_group(terminals, group)
    if count > 0 then return { group = group, count = count } end
  end
  return nil
end

function M.state_key(project, group)
  return "state:" .. project .. ":" .. group
end

-- Adds a state's heading; answers whether it is closed.
local function add_heading(rows, project, group, label, count, view)
  local key = M.state_key(project.name, group)
  local closed = not view.nothing_folded and (FOLDED_AT_FIRST[group] == true) ~= (view.toggled[key] == true)
  rows[#rows + 1] = {
    kind = "state", key = key, project = project.name, nested = project.nested,
    name = label, count = count, closed = closed,
  }
  return closed
end

local function add_group(rows, project, group, label, view)
  local inside = in_group(project.others, group)
  if #inside == 0 then return end
  local closed = add_heading(rows, project, group, label, #inside, view)
  for _, terminal in ipairs(inside) do
    local is_here = terminal.block == view.here
    -- The shell you are in shows even while its heading is folded.
    if not closed or group == "shell" and is_here then
      rows[#rows + 1] = { kind = group == "shell" and "shell" or "chat", project = project.name, nested = project.nested, group = group, terminal = terminal, here = is_here }
    end
  end
end

local function add_ended(rows, project, view)
  if #project.ended == 0 or add_heading(rows, project, "ended", "Ended", #project.ended, view) then return end
  for _, chat in ipairs(project.ended) do
    rows[#rows + 1] = { kind = "ended", project = project.name, nested = project.nested, chat = chat }
  end
end

local function is_closed(project, view)
  if view.nothing_folded then return false end
  if project.nested then return view.open ~= project.name end
  return view.toggled[M.NO_PROJECT] == true
end

-- A project's heading is its main chat, when it has one; main_ended: that chat, once it ended.
local function add_project(rows, project, view)
  local closed, urgent = is_closed(project, view), most_urgent(project.others)
  local main = project.main
  rows[#rows + 1] = {
    kind = project.nested and "project" or "no_project", key = M.NO_PROJECT, heading = true, project = project.name, name = project.name,
    closed = closed, group = main and M.group(main) or urgent and urgent.group or "idle", hidden = closed and urgent or nil,
    is_empty = #project.others + #project.ended == 0, terminal = main, main_ended = project.main_ended, here = main and main.block == view.here,
  }
  if closed then return end
  for _, state in ipairs(STATES) do add_group(rows, project, state[1], state[2], view) end
  add_ended(rows, project, view)
end

-- Those that changed last come first; the rest stay as they are listed.
function M.newest_first(terminals, changed_at)
  local place = {}
  for i, terminal in ipairs(terminals) do place[terminal] = i end
  table.sort(terminals, function(a, b)
    local at, other = changed_at(a), changed_at(b)
    if at ~= other then return at > other end
    return place[a] < place[b]
  end)
end

local function sort_into(projects, found)
  for _, terminal in ipairs(found.terminals) do
    local project = projects[terminal.project]
    if found.main[project.name] == terminal.block then project.main = terminal else table.insert(project.others, terminal) end
  end
  for _, chat in ipairs(found.ended) do
    local project = projects[chat.project]
    if project and found.main[project.name] == chat.block then project.main_ended = chat
    elseif project then table.insert(project.ended, chat) end
  end
end

-- The projects' names in the order they are known in, new ones last. Rex lists sessions by age, so without this a chat
-- that moved would take its project's place along.
function M.in_order(known, sessions)
  local is_there, names = {}, {}
  for _, session in ipairs(sessions) do is_there[session.project] = session.project ~= M.NO_PROJECT end
  local function add(name)
    if is_there[name] then names[#names + 1] = name end
    is_there[name] = false
  end
  for _, name in ipairs(known) do add(name) end
  for _, session in ipairs(sessions) do add(session.project) end
  return names
end

-- Sessions of the same name are one project; those of none come last.
local function projects_of(found)
  local projects, by_name = {}, {}
  local function add(name)
    by_name[name] = { name = name, nested = name ~= M.NO_PROJECT, others = {}, ended = {} }
    return by_name[name]
  end
  local loose = add(M.NO_PROJECT)
  for _, name in ipairs(found.projects) do projects[#projects + 1] = add(name) end
  projects[#projects + 1] = loose
  sort_into(by_name, found)
  for _, project in ipairs(projects) do M.newest_first(project.others, found.changed_at) end
  return projects
end

-- found: { projects = names (in_order), terminals, ended = chats, main = { project = block }, changed_at(terminal) }.
-- view: { here = the terminal in focus, open = the project unfolded, toggled = the headings folded, or unfolded, against
-- their default, nothing_folded }.
function M.build(found, view)
  local rows = { { kind = "projects" } }
  for _, project in ipairs(projects_of(found)) do add_project(rows, project, view) end
  return rows
end

-- The projects' names, as listed.
function M.projects(found)
  local names = {}
  for _, project in ipairs(projects_of(found)) do
    if project.nested then names[#names + 1] = project.name end
  end
  return names
end

-- What wants you: the pinned chats, then those that ask or are ready, the last to change first.
function M.inbox(found, pins)
  local pinned, waiting = {}, {}
  for _, terminal in ipairs(found.terminals) do
    local group = M.group(terminal)
    if pins[terminal.block] then pinned[#pinned + 1] = terminal
    elseif group == "blocked" or group == "done" then waiting[#waiting + 1] = terminal end
  end
  M.newest_first(pinned, found.changed_at)
  M.newest_first(waiting, found.changed_at)
  for _, terminal in ipairs(waiting) do pinned[#pinned + 1] = terminal end
  return pinned
end

-- The first that is_stop after the row in focus, one row at a time, 1 down or -1 up, round the ends.
local function walk(rows, by, is_stop)
  local at = by > 0 and 0 or #rows + 1
  for i, row in ipairs(rows) do
    if row.here then at = i end
  end
  for offset = 1, #rows do
    local terminal = rows[(at + by * offset - 1) % #rows + 1].terminal
    if terminal and is_stop(terminal) then return terminal end
  end
  return nil
end

-- The next chat as drawn, past the shells, as herdr's: also from the shell you are in.
function M.step(rows, by)
  return walk(rows, by, function(terminal) return M.group(terminal) ~= "shell" end)
end

-- The one `by` places after stops[at], round the ends.
local function step_in(stops, at, by)
  if #stops == 0 then return nil end
  local from = at or (by > 0 and 0 or 1)
  return stops[(from + by - 1) % #stops + 1]
end

function M.step_inbox(inbox, here, by)
  local at
  for i, terminal in ipairs(inbox) do
    if terminal.block == here then at = i end
  end
  return step_in(inbox, at, by)
end

-- The next chat from the one in focus that waits for you, round the end.
function M.next_waiting(rows)
  return walk(rows, 1, function(terminal) return M.group(terminal) == "blocked" end)
end

-- The chat that came to need you last.
function M.latest_waiting(found)
  return M.inbox(found, {})[1]
end

return M
