-- The tree's rows, top to bottom: each project (a session), its chats grouped by state, its shells.
local M = {}

-- Most urgent first, as herdr's sidebar.
local STATES = {
  { "blocked", "Needs input" },
  { "working", "Working" },
  { "done", "Ready for review" },
  { "idle", "Idle" },
  { "shell", "Shells" },
}
local FOLDED_AT_FIRST = { shell = true }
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

-- What a folded project hides that waits for you, else what works.
local function most_urgent(terminals)
  for _, group in ipairs({ "blocked", "done", "working" }) do
    local count = #in_group(terminals, group)
    if count > 0 then return { group = group, count = count } end
  end
  return nil
end

local function add_group(rows, project, group, label, here, toggled)
  local inside = in_group(project.terminals, group)
  if #inside == 0 then return end
  local key = "state:" .. project.name .. ":" .. group
  local closed = (FOLDED_AT_FIRST[group] == true) ~= (toggled[key] == true)
  rows[#rows + 1] = { kind = "state", key = key, project = project.name, name = label, count = #inside, closed = closed }
  for _, terminal in ipairs(inside) do
    local is_here = terminal.block == here
    -- The shell you are in shows even while its heading is folded.
    if not closed or is_here then
      rows[#rows + 1] = { kind = group == "shell" and "shell" or "chat", key = terminal.block, project = project.name, group = group, terminal = terminal, here = is_here }
    end
  end
end

local function add_project(rows, project, here, toggled)
  local key = "project:" .. project.name
  local closed = toggled[key] == true
  rows[#rows + 1] = { kind = "project", key = key, project = project.name, name = project.name, closed = closed, waiting = closed and most_urgent(project.terminals) or nil }
  if closed then return end
  for _, state in ipairs(STATES) do
    add_group(rows, project, state[1], state[2], here, toggled)
  end
end

-- Sessions of the same name are one project.
local function projects_of(sessions, terminals)
  local projects, by_name = {}, {}
  for _, session in ipairs(sessions) do
    if not by_name[session.project] then
      by_name[session.project] = { name = session.project, terminals = {} }
      projects[#projects + 1] = by_name[session.project]
    end
  end
  for _, terminal in ipairs(terminals) do table.insert(by_name[terminal.project].terminals, terminal) end
  return projects
end

-- toggled: the headings folded, or unfolded, against their default, by key. here: the terminal in focus.
function M.build(sessions, terminals, here, toggled)
  local rows = {}
  for _, project in ipairs(projects_of(sessions, terminals)) do
    add_project(rows, project, here, toggled)
  end
  return rows
end

-- Every terminal as drawn, and which of them is the one in focus.
local function stops_in(rows)
  local stops, at = {}, nil
  for _, row in ipairs(rows) do
    if row.terminal then
      stops[#stops + 1] = row.terminal
      if row.here then at = #stops end
    end
  end
  return stops, at
end

-- The next terminal from the one in focus, round the ends.
function M.step(rows, by)
  local stops, at = stops_in(rows)
  if #stops == 0 then return nil end
  local from = at or (by > 0 and 0 or 1)
  return stops[(from + by - 1) % #stops + 1]
end

-- The next chat from the one in focus that waits for you, round the end.
function M.next_waiting(rows)
  local stops, at = stops_in(rows)
  for offset = 1, #stops do
    local terminal = stops[((at or 0) + offset - 1) % #stops + 1]
    if M.group(terminal) == "blocked" then return terminal end
  end
  return nil
end

return M
