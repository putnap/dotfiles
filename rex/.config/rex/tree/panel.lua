-- The project panel, as herdr's: beside a project's main chat, what the whole project holds. Its chats by what they need of
-- you, with their last words; below them its pull requests, changes and servers.
local look = require("tree.look")
local rows = require("tree.rows")
local work = require("tree.work")

local M = {}

local COLORS, ICONS, EDGE, ICON_WIDTH = look.COLORS, look.ICONS, look.EDGE, look.ICON_WIDTH

local function chats_of(shared, project)
  local main, others = nil, {}
  for _, terminal in ipairs(shared.terminals) do
    if terminal.project == project and terminal.block == shared.store.main[project] then main = terminal
    elseif terminal.project == project and rows.group(terminal) ~= "shell" then others[#others + 1] = terminal end
  end
  return main, others
end

-- Adds what is not there yet by its key.
local function add_once(list, key, item)
  if list[key] then return end
  list[key] = true
  list[#list + 1] = item
end

-- The main chat runs wherever it was started, so its own folder isn't the project's work; the worktrees it works in are.
local function places_of(shared, main, others)
  local places = {}
  local function add_worktrees(chat)
    for _, worktree in ipairs(work.worktrees(shared, chat)) do places[#places + 1] = worktree end
  end
  if main then add_worktrees(main) end
  for _, chat in ipairs(others) do
    places[#places + 1] = work.place(shared, chat)
    add_worktrees(chat)
  end
  return places
end

local TO_LAND = { open = true, draft = true }

local function add_pull_request(facts, pull_request)
  if not pull_request then return end
  add_once(TO_LAND[pull_request.state] and facts.pull_requests or facts.landed, "#" .. pull_request.number .. pull_request.title, pull_request)
end

local function add_servers(shared, facts, chat)
  for _, terminal in ipairs(shared.beside(chat)) do
    for _, server in ipairs(terminal.ports) do
      add_once(facts.servers, terminal.machine .. server.port, { terminal = terminal, chat = chat, port = server.port })
    end
  end
end

local function by_state(shared, others)
  local states = { blocked = {}, done = {}, working = {}, idle = {} }
  for _, chat in ipairs(others) do table.insert(states[rows.group(chat)], chat) end
  for _, chats in pairs(states) do rows.newest_first(chats, shared.changed_at) end
  return states
end

local function facts_of(shared, project)
  local main, others = chats_of(shared, project)
  local facts = { states = by_state(shared, others), pull_requests = {}, landed = {}, changes = {}, servers = {} }
  for _, place in ipairs(places_of(shared, main, others)) do
    add_pull_request(facts, place.pull_request)
    if place.checkout and place.checkout.changed ~= "" then add_once(facts.changes, place.machine .. place.checkout.top, place) end
  end
  for _, chat in ipairs(work.chats_of(shared, project)) do
    for _, pull_request in ipairs(work.made(shared, chat)) do add_pull_request(facts, pull_request) end
  end
  if main then add_servers(shared, facts, main) end
  for _, chat in ipairs(others) do add_servers(shared, facts, chat) end
  table.sort(facts.landed, function(a, b) return tonumber(a.number) > tonumber(b.number) end)
  return facts
end

-- does, about: as the foot's (foot.lua).
local function line(does, about, spans, right)
  return { row = { kind = "foot", does = does, about = about }, spans = { { COLORS.border, EDGE }, table.unpack(spans) }, right = right }
end

local STATE_WORDS = { { "blocked", "needs you" }, { "working", "working" }, { "done", "to review" }, { "idle", "idle" } }

local function heading(project, facts, width)
  local counts = {}
  for _, state in ipairs(STATE_WORDS) do
    local count = #facts.states[state[1]]
    if count > 0 then
      counts[#counts + 1] = { COLORS[state[1]], "● " }
      counts[#counts + 1] = { COLORS.muted, count .. " " .. state[2] .. "  " }
    end
  end
  local hide = { { color = COLORS.dim, text = "×", button = "hide_panel" } }
  return { line("nothing", nil, { { COLORS.text, look.fit(project, look.room(width) - 2), true } }, hide), line("nothing", nil, counts) }
end

local function section(lines, name, count, width)
  lines[#lines + 1] = { spans = {} }
  lines[#lines + 1] = look.rule(name, { { color = COLORS.dim, text = tostring(count) } }, nil, width)
end

local MOST_SAID_LINES = 4

-- The text in lines of so many cells, the last cut short when there is more.
local function wrapped(text, width)
  local lines = {}
  for word in text:gmatch("%S+") do
    local last = lines[#lines]
    if last and rex.text.width(last) + 1 + rex.text.width(word) <= width then lines[#lines] = last .. " " .. word
    else lines[#lines + 1] = look.fit(word, width) end
  end
  if #lines > MOST_SAID_LINES then lines[MOST_SAID_LINES] = look.fit(lines[MOST_SAID_LINES], width - 2) .. " …" end
  return table.move(lines, 1, math.min(#lines, MOST_SAID_LINES), 1, {})
end

local function pull_request_mark(pull_request)
  return { color = look.pull_request_color(pull_request), text = "#" .. pull_request.number, button = "open_pull_request" }
end

local function add_card(lines, shared, chat, width, context)
  local group, row = rows.group(chat), { kind = "card", terminal = chat }
  local under, room = { COLORS.dim, (" "):rep(ICON_WIDTH) }, look.room(width) - ICON_WIDTH
  local changed_at, _, pull_request = context.changed_at(chat), context.git_of(chat)
  local age = changed_at > 0 and { { color = COLORS.dim, text = look.age(context.now - changed_at) } } or {}
  local place = { { COLORS.border, EDGE }, under }
  local made = pull_request and { pull_request_mark(pull_request) } or {}
  for _, span in ipairs(look.where(chat, room - look.width_of(made), context)) do place[#place + 1] = span end
  local icon = group == "done" and "reviewed" or nil
  lines[#lines + 1] = { row = row, right = age, icon = icon, picture = look.picture(group, context.tick), spans = {
    { COLORS.border, EDGE }, under,
    { COLORS.text, look.fit(look.chat_title(chat, context), room - look.width_of(age)), true },
  } }
  lines[#lines + 1] = { row = row, right = made, icon = icon, spans = place }
  local said = work.about(shared, chat).said
  for _, text in ipairs(wrapped(said ~= "" and said or chat.reason or "", room)) do
    lines[#lines + 1] = { row = row, spans = { { COLORS.border, EDGE }, under, { COLORS.muted, text } } }
  end
end

local CHAT_SECTIONS = { { "Needs you", { "blocked", "done" } }, { "Working", { "working" } }, { "Idle", { "idle" } } }

local function chat_lines(shared, facts, width, context)
  local lines = {}
  for _, named in ipairs(CHAT_SECTIONS) do
    local chats = {}
    for _, group in ipairs(named[2]) do
      for _, chat in ipairs(facts.states[group]) do chats[#chats + 1] = chat end
    end
    if #chats > 0 then section(lines, named[1], #chats, width) end
    for _, chat in ipairs(chats) do
      lines[#lines + 1] = { spans = {} }
      add_card(lines, shared, chat, width, context)
    end
  end
  if #lines == 0 then lines[1] = line("nothing", nil, { { COLORS.dim, look.fit("Nothing else runs in this project yet.", look.room(width)) } }) end
  return lines
end

-- An open one is amber while its checks run, as in herdr's panel; a chat's mark leaves that out.
local function color_of(pull_request)
  if TO_LAND[pull_request.state] and pull_request.checks == "running" then return COLORS.blocked end
  return look.pull_request_color(pull_request)
end

local function pull_request_line(pull_request, width)
  local number = "#" .. pull_request.number .. " "
  local icon = pull_request.state == "merged" and ICONS.merged or ICONS.pull_request
  return line("open", pull_request.url, {
    { color_of(pull_request), icon .. "  " }, { COLORS.dim, number }, { COLORS.text, look.fit(pull_request.title, look.room(width) - #number - 3) },
  })
end

local function change_line(place, width, context)
  local right = {
    { color = look.machine_color(place.machine, context.machines), text = place.machine },
    { color = COLORS.done, text = "+" .. place.checkout.added }, { color = COLORS.failing, text = "−" .. place.checkout.removed },
  }
  return line("review", place, { { COLORS.text, look.fit(place.checkout.top:match("[^/]*$"), width - look.EDGE_WIDTH - look.width_of(right) - 1) } }, right)
end

local function server_line(server, width, context)
  local right = { { color = look.machine_color(server.terminal.machine, context.machines), text = server.terminal.machine }, { color = COLORS.dim, text = ":" .. server.port } }
  local title = look.fit(look.chat_title(server.chat, context), width - look.EDGE_WIDTH - look.width_of(right) - 4)
  return line("open_server", server, { { COLORS.muted, ICONS.globe .. "  " }, { COLORS.text, title } }, right)
end

local MOST_LANDED = 10

local function landed_lines(landed, open, width)
  if #landed == 0 then return {} end
  local chevron = { color = COLORS.dim, text = open and ICONS.open or ICONS.closed }
  local head = look.rule("Merged and closed", { { color = COLORS.dim, text = tostring(#landed) }, chevron }, { kind = "foot", does = "fold", about = "landed" }, width)
  local lines = { { spans = {} }, head }
  for i = 1, open and math.min(#landed, MOST_LANDED) or 0 do lines[#lines + 1] = pull_request_line(landed[i], width) end
  return lines
end

local function work_lines(facts, landed_open, width, context)
  local lines = {}
  local function add(name, items, line_for)
    if #items > 0 then section(lines, name, #items, width) end
    for _, item in ipairs(items) do lines[#lines + 1] = line_for(item, width, context) end
  end
  add("Pull requests", facts.pull_requests, pull_request_line)
  for _, one in ipairs(landed_lines(facts.landed, landed_open, width)) do lines[#lines + 1] = one end
  add("Changes", facts.changes, change_line)
  add("Servers", facts.servers, server_line)
  return lines
end

-- What stays above, what scrolls, what stays below. context: draw.lua's.
function M.lines(shared, project, width, context)
  local facts = facts_of(shared, project)
  return heading(project, facts, width), chat_lines(shared, facts, width, context), work_lines(facts, shared.toggled.landed == true, width, context)
end

return M
