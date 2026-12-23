-- The tree plugin: one process follows the server and draws every tab's tree from it.
local names = require("tree.names")
local server = require("tree.server")
local heard = require("tree.heard")
local rows = require("tree.rows")
local draw = require("tree.draw")
local windows = require("tree.windows")
local tabs = require("tree.tabs")
local panes = require("panes")

local shared = {
  sessions = {}, windows = {}, terminals = {}, machines = {},
  ears = heard.new(),
  since = {},        -- { block = when it began working }
  last_focused = {}, -- { window = its terminal last in focus }: clicking the tree focuses the tree
  toggled = {},      -- the headings folded, or unfolded, against their default
  widths = windows.new_state(),
  opened = {},       -- the requests for a tab already met (tabs.lua)
  tick = 0,
  version = 0,       -- goes up when the trees would look different
  reading_since = nil, -- while a read is under way
  settles_at = 0,    -- until then widths are looked after: they change only when something else does
  read_soon = false,
}

local function note_since(terminals)
  local since = {}
  for _, terminal in ipairs(terminals) do
    if rows.group(terminal) == "working" then since[terminal.block] = shared.since[terminal.block] or rex.time.now() end
  end
  shared.since = since
end

local function note_focus(found)
  for _, window in ipairs(found.windows) do
    if window.focused ~= window.sidebar then shared.last_focused[window.id] = window.focused end
  end
end

-- A read may wait on a far machine it hears of for the first time; one that failed never ends.
local GIVE_UP_AFTER = 30

local function refresh()
  local now = rex.time.now()
  if shared.reading_since and now - shared.reading_since < GIVE_UP_AFTER then return end
  shared.reading_since = now
  local found = server.read(shared.ears)
  note_since(found.terminals)
  note_focus(found)
  shared.sessions, shared.windows, shared.terminals = found.sessions, found.windows, found.terminals
  shared.version = shared.version + 1
  tabs.open_requested(found.terminals, shared.opened)
  shared.reading_since = nil
end

-- Widths are measured each second and must read the same twice (windows.lua).
local SETTLES_WITHIN = 6

-- Changes come in bursts; one read covers those of a moment.
local function changed()
  shared.settles_at = rex.time.now() + SETTLES_WITHIN
  if shared.read_soon then return end
  shared.read_soon = true
  rex.after(0.1, function()
    shared.read_soon = false
    refresh()
  end)
end

heard.listen(shared.ears, changed)
panes.follow_neovim()
for _, event in ipairs({ "session_view_changed", "session_created", "session_destroyed", "session_label_changed" }) do
  rex.on(event, changed)
end
rex.after(0, function()
  rex.session.attach_all{ event_scope = "session" }
  shared.machines = server.machines()
  refresh()
end)
-- For what no event tells, such as a machine that goes away.
rex.every(3, refresh)
rex.every(1, function()
  if rex.time.now() < shared.settles_at then windows.keep(shared.widths, shared) end
end)
rex.every(0.5, function() shared.tick = shared.tick + 1 end)

local function window_of(sidebar)
  for _, window in ipairs(shared.windows) do
    if window.sidebar == sidebar then return window end
  end
  return nil
end

-- The terminal in focus in this tree's tab, or the last that was while the tree itself has it.
local function in_focus(self, focused)
  if focused and focused ~= self.id then return focused end
  local window = window_of(self.id)
  return window and shared.last_focused[window.id]
end

local function rows_for(self, focused)
  return rows.build(shared.sessions, shared.terminals, in_focus(self, focused), shared.toggled)
end

local function terminal_named(block)
  for _, terminal in ipairs(shared.terminals) do
    if terminal.block == block then return terminal end
  end
  return nil
end

local function focus(terminal)
  local _, problem = rex.session.focus_block{ session_id = terminal.session, block_id = terminal.block }
  if problem then rex.log("warn", "tree: could not focus " .. terminal.title .. ": " .. problem) end
end

-- A click doesn't say which app it came from, but the app that shows a tree owns it.
local function show_session(tree, terminal)
  local viewer = (rex.block(tree):size{} or {}).owner
  if not viewer then return end
  local _, problem = rex.call("client.perform", {
    client_id = viewer, action = "session.select", args = { session_id = terminal.session, window_id = terminal.window },
  })
  if problem then rex.log("warn", "tree: could not show " .. terminal.project .. ": " .. problem) end
end

-- A tree may only touch its own session; the plugin, whose timer this is, may touch every one.
local function go_to(self, terminal)
  local own = window_of(self.id)
  rex.after(0, function()
    focus(terminal)
    if own and own.session ~= terminal.session then show_session(self.id, terminal) end
  end)
end

local function click(self, row)
  if row.terminal then go_to(self, row.terminal) return end
  shared.toggled[row.key] = not shared.toggled[row.key]
  shared.version = shared.version + 1
end

-- A chat's project is its session's name, so it moves with all its tabs, its programs running on.
local function move_to(terminal, project)
  rex.after(0, function()
    local _, problem = rex.session.set_label{ session_id = terminal.session, label = project }
    if problem then rex.log("warn", "tree: could not move " .. terminal.title .. ": " .. problem) end
  end)
end

local function row_at(self, y)
  local line = self.lines and self.lines[self.top + y - 1]
  return line and line.row
end

-- The project a dragged chat would go to if let go here.
local function drop_target(self, y)
  local row, dragged = row_at(self, y), self.pressed and self.pressed.row.terminal
  return row and dragged and row.project ~= dragged.project and row.project or nil
end

local function press(self, y)
  local row = row_at(self, y)
  self.pressed = row and { row = row, y = y }
end

local function drag(self, y)
  if not self.pressed then press(self, y) end
  self.drop_on = drop_target(self, y)
end

-- Rex keeps the press that gives an unfocused pane focus to itself, so a release may come without one.
local function release(self, y)
  if not self.pressed then press(self, y) end
  local pressed, target = self.pressed, drop_target(self, y)
  self.pressed, self.drop_on = nil, nil
  if not pressed then return end
  if target then move_to(pressed.row.terminal, target)
  elseif y == pressed.y then click(self, pressed.row) end
end

local function scroll(self, by)
  self.top = math.max(1, math.min(self.top + by, #(self.lines or {})))
end

-- Every folder in use, each once, then every machine's home.
local function places()
  local found, seen = {}, {}
  for _, terminal in ipairs(shared.terminals) do
    local key = terminal.machine .. ":" .. terminal.folder
    if terminal.folder ~= "" and not seen[key] then
      seen[key] = true
      found[#found + 1] = { name = draw.place(terminal.folder), machine = terminal.machine, host = terminal.host, folder = terminal.folder }
    end
  end
  for _, machine in ipairs(shared.machines) do
    found[#found + 1] = { name = "home", machine = machine.label, host = machine.host, folder = "" }
  end
  return found
end

local Sidebar = rex.block_type{ name = names.SIDEBAR, title = "Tree" }

function Sidebar:create()
  self.top = 1
  self:every(0.25, function() self:redraw_if_changed() end)
end

-- What it was drawn from: a tree nobody touches, with nothing at work, is not drawn again.
function Sidebar:redraw_if_changed()
  local spinning = next(shared.since) and shared.tick or 0
  local drawn_from = shared.version .. ":" .. spinning .. ":" .. (self.drop_on or "") .. ":" .. self.top
  if drawn_from == self.drawn_from then return end
  self.drawn_from = drawn_from
  self:redraw()
end

function Sidebar:draw(frame)
  self.lines = draw.lines(rows_for(self), frame.width, { tick = shared.tick, now = rex.time.now(), since = shared.since, machines = shared.machines })
  self.top = math.max(1, math.min(self.top, #self.lines - frame.height + 1))
  draw.paint(frame, self.lines, self.top, self.drop_on)
end

Sidebar.on.resize = function(self)
  changed()
  self.drawn_from = nil
  self:redraw_if_changed()
end

Sidebar.on.mouse = function(self, event)
  if event.kind == "wheel" then scroll(self, event.dy * 3)
  elseif event.kind == "press" and event.button == "left" then press(self, event.y)
  elseif event.kind == "move" then drag(self, event.y)
  elseif event.kind == "release" then release(self, event.y) end
  self:redraw_if_changed()
end

Sidebar.methods = {
  step = {
    description = "The terminal `by` rows from the one in focus",
    args = { by = "integer", focused = "string?" },
    run = function(self, args) return { terminal = rows.step(rows_for(self, args.focused), args.by) } end,
  },
  next_waiting = {
    description = "The next chat that waits for you",
    args = { focused = "string?", by = "integer?" },
    run = function(self, args)
      local nothing_folded = {}
      return { terminal = rows.next_waiting(rows.build(shared.sessions, shared.terminals, in_focus(self, args.focused), nothing_folded)) }
    end,
  },
  here = {
    description = "Where the terminal in focus is, for a new one beside it",
    args = { focused = "string?", by = "integer?" },
    run = function(self, args)
      local terminal = terminal_named(in_focus(self, args.focused)) or {}
      return { host = terminal.host, cwd = terminal.folder }
    end,
  },
  places = {
    description = "Every folder and machine a new terminal can start in",
    args = { focused = "string?", by = "integer?" },
    run = function() return { places = places() } end,
  },
  toggle = {
    description = "Narrows every tree to a strip, or widens it again",
    args = { focused = "string?", by = "integer?" },
    run = function()
      shared.widths.narrow = not shared.widths.narrow
      changed()
    end,
  },
}
