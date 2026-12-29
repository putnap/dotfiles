-- The rows as lines of text, in herdr's look: Catppuccin Mocha, a chat's place under its title.
local look = require("tree.look")
local keys = require("keys")

local M = {}

local COLORS, ICONS = look.COLORS, look.ICONS
local GUIDE, EDGE, EDGE_WIDTH, ICON_WIDTH, GAP = look.GUIDE, look.EDGE, look.EDGE_WIDTH, look.ICON_WIDTH, look.GAP
-- The room of a chat's state, which is a picture (cards.pl).
local UNDER_MARK = (" "):rep(ICON_WIDTH)
-- What the top row's icons do, as herdr's, what the row says while the mouse is on one, and the action whose key it adds.
local TOP_ICONS = {
  { "search", ICONS.search, "Go to a chat", "search" }, { "commands", ICONS.commands, "Commands", "client.palette.toggle" },
  { "add_machine", ICONS.server, "Add a machine", "client.host.add" }, { "settings", ICONS.settings, "Settings", "client.settings" },
  { "new_loose_chat", ICONS.edit, "New chat" }, { "narrow_or_widen", ICONS.sidebar, "Narrow", "tree_toggle" },
}

local function chevron(row)
  return { color = COLORS.dim, text = row.closed and ICONS.closed or ICONS.open, button = "fold" }
end

local function indent(row)
  return row.nested and GUIDE or EDGE
end

local function indented(row, ...)
  return { { COLORS.border, indent(row) }, ... }
end

local function plus(button)
  return { color = COLORS.dim, text = ICONS.plus, button = button }
end

local function projects_lines(row, width)
  return { { spans = {} }, look.rule("Projects", { plus("new_project") }, row, width) }
end

local function no_project_lines(row, width)
  return { { spans = {} }, look.rule(row.name, { plus("new_chat"), chevron(row) }, row, width) }
end

local function hidden_mark(hidden)
  local sign = hidden.group == "done" and ICONS.check or "●"
  return { color = COLORS[hidden.group], text = sign .. " " .. hidden.count }
end

-- A project with a main chat wears its state; one without, that of what is in it.
local function project_lines(row, width, context)
  local right = { plus("new_chat"), chevron(row) }
  local ports = row.terminal and look.globe(context.beside(row.terminal))
  if ports then table.insert(right, 1, ports) end
  if row.hidden then table.insert(right, 1, hidden_mark(row.hidden)) end
  local group = row.main_ended and "ended" or row.group
  return { { spans = {} }, { row = row, right = right, picture = look.picture(group, context.tick), spans = {
    { COLORS.border, EDGE }, { COLORS.dim, UNDER_MARK },
    { row.main_ended and COLORS.muted or COLORS.text, look.fit(row.name, width - EDGE_WIDTH - ICON_WIDTH - look.width_of(right) - 1), true },
  } } }
end

local function state_lines(row)
  local right = { { color = COLORS.dim, text = tostring(row.count) }, chevron(row) }
  return { { spans = indented(row) }, { row = row, right = right, spans = indented(row, { COLORS.muted, row.name }) } }
end

local function chat_marks(terminal, context)
  local checkout, pull_request = context.git_of(terminal)
  local marks = {}
  -- The icon is drawn wider than its cell.
  if pull_request then
    marks[#marks + 1] = { color = look.pull_request_color(pull_request), text = (pull_request.state == "merged" and ICONS.merged or ICONS.pull_request) .. " ", button = "open_pull_request" }
  end
  if checkout and checkout.changed ~= "" then marks[#marks + 1] = { color = COLORS.changes, text = "●", button = "review" } end
  marks[#marks + 1] = look.globe(context.beside(terminal))
  return marks
end

-- Claude keeps a conversation cached for an hour after its turn; a reply later than that writes it all again.
local CACHED_FOR, WARNS_WITHIN = 60 * 60, 10 * 60

local function cache_mark(group, changed_at, now)
  local left = changed_at + CACHED_FOR - now
  if group == "working" or changed_at == 0 or left <= 0 or left > WARNS_WITHIN then return nil end
  return { color = COLORS.changes, text = "cache " .. math.ceil(left / 60) .. "m" }
end

-- Beside a chat's title: how long it has worked or keeps its cache, its pin, and for the one you are on its menu.
local function title_marks(row, context)
  local terminal, changed_at, marks = row.terminal, context.changed_at(row.terminal), {}
  if context.pins[terminal.block] then marks[#marks + 1] = { color = COLORS.pinned, text = ICONS.pin .. " " } end
  if row.group == "working" then marks[#marks + 1] = { color = COLORS.working, text = look.age(context.now - changed_at) } end
  marks[#marks + 1] = cache_mark(row.group, changed_at, context.now)
  if row.here then marks[#marks + 1] = { color = COLORS.muted, text = "⋯", button = "menu" } end
  return marks
end

local function chat_lines(row, width, context)
  local terminal, start = row.terminal, rex.text.width(indent(row)) + ICON_WIDTH
  local above, below = title_marks(row, context), chat_marks(terminal, context)
  local receded = row.group == "idle" and not row.here
  local icon = row.group == "done" and "reviewed" or nil
  local lines = {
    { spans = indented(row) },
    { row = row, right = above, icon = icon, picture = look.picture(row.group, context.tick), spans = indented(row,
      { COLORS.dim, UNDER_MARK },
      { receded and COLORS.receded or COLORS.text, look.fit(look.chat_title(terminal, context), width - start - look.width_of(above) - 1) }) },
  }
  if terminal.reason then
    lines[3] = { row = row, spans = indented(row, { COLORS.blocked, UNDER_MARK .. look.fit(terminal.reason, width - start - EDGE_WIDTH) }) }
  end
  local place = indented(row, { COLORS.dim, UNDER_MARK })
  for _, span in ipairs(look.where(terminal, width - start - look.width_of(below) - 1, context)) do place[#place + 1] = span end
  lines[#lines + 1] = { row = row, right = below, icon = icon, spans = place }
  return lines
end

local function ended_lines(row, width, context)
  local chat, room = row.chat, width - rex.text.width(indent(row)) - ICON_WIDTH - EDGE_WIDTH
  local machine = { look.machine_color(chat.machine, context.machines), UNDER_MARK .. chat.machine }
  return {
    { spans = indented(row) },
    { row = row, picture = look.picture("ended", context.tick), spans = indented(row, { COLORS.dim, UNDER_MARK .. look.fit(chat.title, room) }) },
    { row = row, spans = indented(row, machine, { COLORS.dim, look.fit(" · " .. look.place(chat.folder), room - rex.text.width(chat.machine)) }) },
  }
end

local function shell_lines(row, width, context)
  local marks = { look.globe({ row.terminal }) }
  local spans = indented(row, { COLORS.shell, look.mark("shell") .. " " })
  for _, span in ipairs(look.where(row.terminal, width - rex.text.width(indent(row)) - ICON_WIDTH - look.width_of(marks) - 1, context)) do spans[#spans + 1] = span end
  return { { spans = indented(row) }, { row = row, right = marks, spans = spans } }
end

-- Narrowed, the tree is a strip: each project and chat as its mark and the start of its name.
local function narrow_line(row, name, width, context)
  local group = row.main_ended and "ended" or row.group
  return { row = row, picture = look.picture(group, context.tick), spans = {
    { COLORS.border, EDGE }, { COLORS.dim, UNDER_MARK },
    { row.here and COLORS.text or COLORS.muted, look.fit(name, look.room(width) - ICON_WIDTH), row.kind == "project" },
  } }
end

local NARROW_LINES = {
  project = function(row, width, context) return { { spans = {} }, narrow_line(row, row.name, width, context) } end,
  no_project = function(_, width) return { { spans = {} }, look.border(width) } end,
  chat = function(row, width, context) return { narrow_line(row, look.chat_title(row.terminal, context), width, context) } end,
}

local function no_lines() return {} end

local LINES = {
  projects = projects_lines, project = project_lines, no_project = no_project_lines, state = state_lines,
  chat = chat_lines, shell = shell_lines, ended = ended_lines,
}
-- context: { tick, now, changed_at(terminal), pins, machines, beside(terminal) = those of its session,
-- git_of(terminal) = its checkout, its pull request }.
function M.lines(rows, width, context)
  local lines = {}
  for _, row in ipairs(rows) do
    local draw = LINES[row.kind]
    if width < look.NARROWER_THAN then draw = NARROW_LINES[row.kind] or no_lines end
    for _, line in ipairs(draw(row, width, context)) do lines[#lines + 1] = line end
  end
  return lines
end

-- "Settings  ⌘,"
local function with_key(label, action)
  local key = action and keys.glyphs_of(action)
  return key and label .. "  " .. key or label
end

-- The row above the tree, which stays when it scrolls.
function M.top(width)
  local icons = {}
  for _, icon in ipairs(TOP_ICONS) do
    if width >= look.NARROWER_THAN then icons[#icons + 1] = { color = COLORS.muted, text = icon[2], button = icon[1], hint = with_key(icon[3], icon[4]) } end
  end
  if #icons == 0 then icons[1] = { color = COLORS.muted, text = ICONS.sidebar, button = "narrow_or_widen", hint = with_key("Widen", "tree_toggle") } end
  local room = width - EDGE_WIDTH - look.width_of(icons) - 1
  for _, icon in ipairs(icons) do icon.hint = look.fit(icon.hint, room) end
  return { { row = { kind = "top" }, right = icons, spans = { { COLORS.border, "" } } } }
end

-- As herdr's: how long a working chat has worked, or since when an idle one is. What waits for you needs no time.
local function state_mark(terminal, group, context)
  local mark, changed_at = look.mark(group, context.tick):gsub("^ ", ""), context.changed_at(terminal)
  local age = changed_at > 0 and look.age(context.now - changed_at)
  if age and group == "idle" then return { color = COLORS.idle, text = age } end
  return { color = COLORS[group], text = age and group == "working" and mark .. " " .. age or mark }
end

local function card_lines(terminal, here, width, context)
  local group, row = context.group(terminal), { kind = "card", terminal = terminal, here = terminal.block == here }
  local marks = { state_mark(terminal, group, context) }
  if context.pins[terminal.block] then table.insert(marks, 1, { color = COLORS.pinned, text = ICONS.pin }) end
  local title = { row = row, right = marks, spans = {
    { COLORS.border, EDGE }, { COLORS.text, look.fit(look.chat_title(terminal, context), width - EDGE_WIDTH - look.width_of(marks) - 1) },
  } }
  local place = { { COLORS.border, EDGE } }
  for _, span in ipairs(look.where(terminal, look.room(width), context)) do place[#place + 1] = { COLORS.dim, span[2] } end
  return { { spans = {} }, title, { row = row, spans = place } }
end

-- What wants you, below the tree, where it stays too; nothing when nobody does. cards: those in view, of so many.
function M.inbox(cards, count, closed, here, width, context)
  if count == 0 or width < look.NARROWER_THAN then return {} end
  local row = { kind = "inbox", key = "inbox", closed = closed }
  local right = { { color = COLORS.dim, text = tostring(count) }, chevron(row) }
  local lines = { look.border(width), { row = row, right = right, spans = { { COLORS.border, EDGE }, { COLORS.dim, "Inbox" } } } }
  if closed then return lines end
  for _, terminal in ipairs(cards) do
    for _, line in ipairs(card_lines(terminal, here, width, context)) do lines[#lines + 1] = line end
  end
  lines[#lines + 1] = { spans = {} }
  return lines
end

-- What on a line does something besides its row: { button, from, to = its cells, the first being 1, text, color, hint }.
-- One on the right has a cell more on each side.
local function buttons_in(line, width)
  local buttons, from = {}, width - look.width_of(line.right or {}) + 1
  if line.icon then
    local before = rex.text.width(line.spans[1][2])
    buttons[1] = { button = line.icon, from = before + 1, to = before + ICON_WIDTH - 1, text = "" }
  end
  for _, span in ipairs(line.right or {}) do
    local to = from + rex.text.width(span.text)
    if span.button then buttons[#buttons + 1] = { button = span.button, from = from - 1, to = to, text = " " .. span.text .. " ", color = span.color, hint = span.hint } end
    from = to + GAP
  end
  return buttons
end

-- What a click at x on a line does besides its row; nil for the row itself.
function M.button_at(line, x, width)
  for _, button in ipairs(buttons_in(line, width)) do
    if x >= button.from and x <= button.to then return button.button end
  end
  return nil
end

local function is_lit(row, drop_on)
  if not row then return false end
  if drop_on then return row.heading and row.project == drop_on end
  return row.here
end

local function rgb(color)
  local red, green, blue = color:match("#(%x%x)(%x%x)(%x%x)")
  return tonumber(red, 16) .. ";" .. tonumber(green, 16) .. ";" .. tonumber(blue, 16)
end

-- On the pane's own background, which lets Rex's glass through as beside the tree.
local function painted(text, color, bold)
  return string.format("\27[0;%s38;2;%sm%s", bold and "1;" or "", rgb(color), (text:gsub("%c", "")))
end

local function painted_line(line, width)
  local parts, used = {}, 0
  for _, span in ipairs(line.spans) do
    parts[#parts + 1] = painted(span[2], span[1], span[3])
    used = used + rex.text.width(span[2])
  end
  parts[#parts + 1] = painted((" "):rep(width - used - look.width_of(line.right or {})), COLORS.text)
  for i, span in ipairs(line.right or {}) do
    parts[#parts + 1] = painted((i > 1 and (" "):rep(GAP) or "") .. span.text, span.color)
  end
  parts[#parts + 1] = painted(line.last or EDGE, COLORS.border)
  return table.concat(parts)
end

local NOT_CLICKED = { top = true, projects = true }

local function is_clicked(row)
  return row ~= nil and not NOT_CLICKED[row.kind] and row.does ~= "nothing"
end

local function painted_button(button)
  if button.text == "" then return "" end
  local hint = button.hint and "\27[" .. EDGE_WIDTH + 1 .. "G" .. painted(button.hint, COLORS.dim) or ""
  return hint .. "\27[" .. button.from .. "G" .. painted(button.text, COLORS.text)
end

-- The lines in view, for every row of the pane, each as pane.pl takes it: { its row's first line, or "" when a click there
-- does nothing, 1 when lit, the cells before its card, its picture, the line, then for each button its first and last cell and it under
-- the mouse }.
-- drop_on: the project a dragged chat is over, lit instead of the terminal in focus.
function M.screen(lines, width, height, drop_on)
  local screen, first_of = {}, {}
  for y = 1, height do
    local line = lines[y] or { spans = {} }
    local clicked = is_clicked(line.row)
    if clicked then first_of[line.row] = first_of[line.row] or y end
    local parts = {
      clicked and first_of[line.row] or "", clicked and is_lit(line.row, drop_on) and 1 or 0,
      clicked and rex.text.width(line.spans[1][2]) or 0, line.picture or "", painted_line(line, width),
    }
    for _, button in ipairs(buttons_in(line, width)) do
      table.move({ button.from, button.to, painted_button(button) }, 1, 3, #parts + 1, parts)
    end
    screen[y] = table.concat(parts, "\31")
  end
  return screen
end

return M
