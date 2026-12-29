-- The look every view of the tree shares: herdr's colors and icons, Catppuccin Mocha, and how a chat, its place and its
-- marks are written. A line is { row, spans = { { color, text, bold } }, right = marks, picture = its chat's state, icon = the
-- button on that, tip = what it says of itself when the mouse rests on it, mark_tip = the same of that state }, a mark
-- { color, text, button, tip }.
local M = {}

local COLORS = {
  border = "#45475a", text = "#cdd6f4", muted = "#a6adc8", receded = "#878ca5", dim = "#6c7086",
  blocked = "#fab387", working = "#89b4fa", done = "#a6e3a1", idle = "#6c7086", shell = "#6c7086", ended = "#6c7086", pinned = "#6c7086", changes = "#f9e2af", failing = "#f38ba8",
}
local PULL_REQUEST_COLORS = { open = "#a6e3a1", draft = "#6c7086", merged = "#f5c2e7", closed = "#f38ba8" }
local MACHINE_WHEEL = { "#5b8def", "#e3814f", "#3fae6a", "#d9649a", "#22a99a", "#8b7cf6" }
local REPOSITORY_WHEEL = { "#d9649a", "#8b7cf6", "#22a99a", "#d4a72c", "#4fb3d9", "#c0563f" }

-- Codicons, which Maple Mono NF has.
local ICONS = {
  check = "\238\174\164", plus = "\238\169\160", open = "\238\170\180", closed = "\238\170\182", terminal = "\238\170\133",
  pull_request = "\238\169\164", merged = "\238\171\190", globe = "\238\172\129", pin = "\238\172\171",
  search = "\238\169\173", settings = "\238\173\145", sidebar = "\238\176\130",
  -- Octicons and Material's, drawn thinner than the codicons of these.
  server = "\239\145\179", commands = "\243\176\152\179", edit = "\243\176\164\140",
}
-- Three cells each, as herdr's, in the middle of the line.
local SPINNER = { "⠶⠤⠤", "⠤⠶⠤", "⠤⠤⠶", "⠤⠶⠤" }
local QUESTION = { "⠤⠦⠤", "⠤⠦⠤", "⠤⠦⠤", "⠤⠤⠤" }
local MARKS = { done = " " .. ICONS.check .. " ", idle = "⠤⠤⠤", shell = " " .. ICONS.terminal .. " ", ended = " ○ " }

-- Where a row's own text starts: under its project's line, or at the edge. On the right it ends as far from the edge.
local GUIDE, EDGE = "   │ ", "  "
local EDGE_WIDTH = #EDGE
local ICON_WIDTH = 4
-- A tree this narrow is a strip of marks and short names. Rex draws no pane narrower than 18 columns or so.
M.NARROWER_THAN = 22
local DEFAULT_BRANCHES = { main = true, master = true }

function M.pull_request_color(pull_request)
  local to_land = pull_request.state == "open" or pull_request.state == "draft"
  return to_land and pull_request.checks == "failing" and COLORS.failing or PULL_REQUEST_COLORS[pull_request.state]
end

local STATE_WORDS = { blocked = "Needs you", working = "Working", done = "Ready for review", idle = "Idle", ended = "Ended", shell = "Shell" }

function M.state_word(group)
  return STATE_WORDS[group]
end

-- "14:32" today, else "Nov 8 14:32".
local function clock_time(at, now)
  return (os.date(os.date("%Y%m%d", at) == os.date("%Y%m%d", now) and "%H:%M" or "%b %d %H:%M", at):gsub("^(%a+) 0", "%1 "))
end

function M.since(group, at, now)
  return STATE_WORDS[group] .. " since " .. clock_time(at, now)
end

-- "#12 open · checks failing"
function M.pull_request_tip(pull_request)
  local checks = pull_request.checks ~= "" and " · checks " .. pull_request.checks or ""
  return "#" .. pull_request.number .. " " .. pull_request.state .. checks
end

function M.mark(group, tick)
  if group == "working" then return SPINNER[tick % #SPINNER + 1] end
  if group == "blocked" then return QUESTION[tick % #QUESTION + 1] end
  return MARKS[group]
end

-- The same as cards.pl draws it, which can stand between two lines: "GROUP:FRAME:COLOR".
function M.picture(group, tick)
  return group .. ":" .. (group == "working" and tick % #SPINNER + 1 or group == "blocked" and tick % #QUESTION + 1 or 1) .. ":" .. COLORS[group]:sub(2)
end

function M.age(seconds)
  if seconds < 60 then return "<1m" end
  if seconds < 3600 then return math.floor(seconds / 60) .. "m" end
  return math.floor(seconds / 3600) .. "h"
end

-- The cells between the edges.
function M.room(width)
  return width - 2 * EDGE_WIDTH
end

function M.fit(text, width)
  return rex.text.truncate(text, math.max(width, 0), "…")
end

-- "pickitoo · eng-7284": a worktree's repository, then its own folder; else the folder alone.
function M.place(folder)
  local repository, worktree = folder:match("([^/]+)/%.claude/worktrees/([^/]+)")
  if repository then return repository .. " · " .. worktree end
  return folder:match("([^/]+)/*$") or folder
end

-- A ticket in a branch (feature/eng-2919-flag-ui) says more in less room.
local function ticket_of(branch)
  local ticket = branch:match("%a+%-%d+")
  return ticket and ticket:upper() or branch:match("[^/]*$")
end

function M.machine_color(machine, machines)
  for i, known in ipairs(machines) do
    if known.label == machine then return MACHINE_WHEEL[(i - 1) % #MACHINE_WHEEL + 1] end
  end
  return COLORS.dim
end

-- By its name, so that it is the same each time and on every machine.
function M.repository_color(name)
  local sum = 0
  for i = 1, #name do sum = sum + name:byte(i) end
  return REPOSITORY_WHEEL[sum % #REPOSITORY_WHEEL + 1]
end

-- "devbox · pickitoo · ENG-7768", each part in its color, cut to the width.
function M.where(terminal, width, context)
  local spans = { { M.machine_color(terminal.machine, context.machines), terminal.machine } }
  local checkout = context.git_of(terminal)
  local left = width - rex.text.width(terminal.machine)
  local function add(color, text)
    local shown = M.fit(" · " .. text, left)
    left = left - rex.text.width(shown)
    spans[#spans + 1] = { color, shown }
  end
  if not terminal.reachable then
    add(COLORS.dim, "unreachable")
  elseif not checkout then
    add(COLORS.dim, M.place(terminal.folder))
  else
    add(M.repository_color(checkout.repository), checkout.repository)
    if checkout.branch ~= "" and not DEFAULT_BRANCHES[checkout.branch] then add(COLORS.dim, ticket_of(checkout.branch)) end
  end
  return spans
end

function M.chat_title(terminal, context)
  local title = terminal.title ~= "" and terminal.title or terminal.message or terminal.program or "terminal"
  local checkout = context.git_of(terminal)
  local ticket, rest = title:match("^(%a+%-%d+)[%s:-]+(.+)")
  -- The line below names the ticket.
  if checkout and ticket and ticket:upper() == ticket_of(checkout.branch) then return rest end
  return title
end

-- Between those on the right.
local GAP = 2

function M.width_of(marks)
  local width = EDGE_WIDTH
  for i, span in ipairs(marks) do width = width + rex.text.width(span.text) + (i > 1 and GAP or 0) end
  return width
end

-- From edge to edge, above a part that stays in view.
function M.border(width)
  return { spans = { { COLORS.border, ("─"):rep(width - 1) } }, last = "─" }
end

function M.rule(name, right, row, width)
  local taken = EDGE_WIDTH + rex.text.width(name) + 1 + M.width_of(right) + 1
  return { row = row, right = right, spans = { { COLORS.border, EDGE }, { COLORS.dim, name .. " " }, { COLORS.border, ("─"):rep(width - taken - 1) } } }
end

-- Each port once: two chats beside each other can share a server that runs detached.
function M.servers_of(terminals)
  local servers, seen = {}, {}
  for _, terminal in ipairs(terminals) do
    for _, server in ipairs(terminal.ports) do
      if not seen[server.port] then servers[#servers + 1] = server end
      seen[server.port] = true
    end
  end
  return servers
end

function M.globe(terminals)
  local servers, ports = M.servers_of(terminals), {}
  if #servers == 0 then return nil end
  for i, server in ipairs(servers) do ports[i] = ":" .. server.port end
  return { color = COLORS.muted, text = ICONS.globe .. " ", button = "open_ports", tip = "Listening on " .. table.concat(ports, " ") }
end

-- The text in lines of so many cells, no more than `most`, the last cut short when there is more.
function M.wrapped(text, width, most)
  local lines = {}
  for word in text:gmatch("%S+") do
    local last = lines[#lines]
    if last and rex.text.width(last) + 1 + rex.text.width(word) <= width then lines[#lines] = last .. " " .. word
    else lines[#lines + 1] = M.fit(word, width) end
  end
  if #lines > most then lines[most] = M.fit(lines[most], width - 2) .. " …" end
  return table.move(lines, 1, math.min(#lines, most), 1, {})
end

M.COLORS, M.ICONS = COLORS, ICONS
M.GUIDE, M.EDGE, M.EDGE_WIDTH, M.ICON_WIDTH, M.GAP = GUIDE, EDGE, EDGE_WIDTH, ICON_WIDTH, GAP

return M
