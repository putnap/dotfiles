-- The tree plugin: one process follows the server and draws every tab's tree from it.
local names = require("tree.names")
local server = require("tree.server")
local heard = require("tree.heard")
local rows = require("tree.rows")
local draw = require("tree.draw")
local look = require("tree.look")
local windows = require("tree.windows")
local tabs = require("tree.tabs")
local git = require("tree.git")
local background = require("tree.background")
local said = require("tree.said")
local work = require("tree.work")
local shelves = require("tree.shelves")
local foot = require("tree.foot")
local panel = require("tree.panel")
local popup = require("tree.popup")
local pane = require("tree.pane")
local store = require("tree.store")
local chats = require("tree.chats")
local ready = require("tree.ready")
local reports = require("tree.reports")
local actions = require("tree.actions")
local menu = require("tree.menu")
local linear = require("tree.linear")
local prefix = require("tree.prefix")
local past = require("tree.past")
local clicked = require("tree.clicked")
local panes = require("panes")
local tools = require("tools")
local servers = require("tree.servers")

local shared = {
  sessions = {}, projects = {}, windows = {}, terminals = {}, machines = {},
  ended = {},        -- the projects' chats that ended (chats.lua)
  coming_back = {},  -- { chat that ended = the terminal it comes back in }, by block (actions.lua)
  store = store.load(),
  looks = ready.new(),
  ears = heard.new(),
  git = git.new(),
  said = said.new(),
  shelves = shelves.new(),
  servers = servers.new(),
  past = past.new(),
  underway = background.new(), -- what actions.lua waits for
  changed = {},      -- { block = { group, at } }: since when it is in its state, 0 when that isn't known
  animated = false,  -- while a chat works or waits
  pressed_at = 0,    -- when the mouse was last pressed in a tree
  popup = popup.new(),
  tools_seen = {},   -- { block = true } of what floats over a tab and had the focus (tools.lua)
  last_focused = {}, -- { window = its pane last in focus, by block }: clicking the tree focuses the tree
  last_terminal = {}, -- the same without the file browser, which is no terminal
  toggled = {},      -- the headings folded, or unfolded, against their default
  opened = {},       -- the requests for a tab already met (tabs.lua)
  tick = 0,
  version = 0,       -- goes up when the trees would look different
  reading_since = nil, -- while a read is under way
  settles_at = 0,    -- until then widths are looked after: they change only when something else does
  read_soon = false,
  read_again = false, -- something changed while a read was under way
  reads = 0,         -- how many have ended
}
shared.main = shared.store.main
shared.widths = windows.new_state(shared.store.width, shared.store.tab_columns)

function shared.changed_at(terminal)
  return shared.changed[terminal.block] and shared.changed[terminal.block].at or 0
end

function shared.terminal_named(block)
  for _, terminal in ipairs(shared.terminals) do
    if terminal.block == block then return terminal end
  end
  return nil
end

-- The terminals of a chat's session, itself among them: what it runs in other tabs is its own.
function shared.beside(terminal)
  local found = {}
  for _, other in ipairs(shared.terminals) do
    if other.session == terminal.session then found[#found + 1] = other end
  end
  return found
end

-- One for each tree, and each project panel beside a main chat, by its pane's block: { id, panel = it is one, found_at, width, height, top = the first of the tree's lines in view,
-- tips = the tips it has, shows_tips = its program can, which one from before there were tips cannot,
-- first_card = the first of the inbox in view, inbox = the lines that one takes, edge_pressed_at,
-- ready = its program runs, lines = those in view, shown = them as text, title = the one its tab wears, drawn_from, pressed, drop_on,
-- opened = the project unfolded in it, false for none; nil before that is known,
-- reveals, reveals_until = the chat gone to there, scrolled into view until then }.
local trees = {}

local function measure(tree, size)
  if tree.width == size.columns and tree.height == size.rows then return end
  tree.width, tree.height = size.columns or 0, size.rows or 0
  tree.shown, tree.drawn_from = {}, nil
end

local function wake(tree, shows_tips)
  tree.ready, tree.width, tree.title, tree.tips, tree.shows_tips = true, 0, nil, "", shows_tips == 1
  measure(tree, names.ask(tree.id, "size"))
end

-- { block = whether it shows tips } of the panes that were ready before a read found them.
local ready_early = {}

local function note_trees(windows)
  local found = {}
  local function note(id, is_panel)
    if id then found[id] = trees[id] or { id = id, panel = is_panel, found_at = rex.time.now(), width = 0, height = 0, top = 1, first_card = 1, inbox = { from = 1, to = 0 }, edge_pressed_at = 0, ready = false, shown = {} } end
  end
  for _, window in ipairs(windows) do
    note(window.sidebar, false)
    note(window.panel, true)
  end
  trees = found
  for id, shows_tips in pairs(ready_early) do
    if trees[id] then
      ready_early[id] = nil
      wake(trees[id], shows_tips)
    end
  end
end

-- The tab a tree is in.
local function window_of(id)
  for _, window in ipairs(shared.windows) do
    if window.sidebar == id or window.panel == id then return window end
  end
  return nil
end

local STARTS_WITHIN = 5

-- A pane that runs from before this plugin started is asked to report again. After a restart Rex gives a pane a
-- plain shell: that pane goes, and windows.lua adds a new one.
local function greet_or_close()
  for id, tree in pairs(trees) do
    local window = window_of(id)
    if window and not tree.ready then
      local runs = pane.program(tree.id)
      if runs == names.PANE_PROGRAM then pane.greet(tree.id)
      elseif rex.time.now() - tree.found_at > STARTS_WITHIN then rex.call("block.close", { session_id = window.session, block_id = tree.id }) end
    end
  end
end

local function note_changes(terminals)
  local changed = {}
  shared.animated = false
  for _, terminal in ipairs(terminals) do
    local group, before = rows.group(terminal), shared.changed[terminal.block]
    if group == "working" or group == "blocked" then shared.animated = true end
    local known = before or group == "working"
    changed[terminal.block] = before and before.group == group and before or { group = group, at = known and rex.time.now() or 0 }
  end
  shared.changed = changed
end

local function note_focus(found)
  for _, terminal in ipairs(found.terminals) do
    for _, window in ipairs(found.windows) do
      if window.focused == terminal.block then shared.last_terminal[window.id] = terminal.block end
    end
  end
  for _, window in ipairs(found.windows) do
    for _, terminal in ipairs(window.terminals) do
      if terminal == window.focused then shared.last_focused[window.id] = terminal end
    end
  end
end

local function pull_request_state(terminal)
  local _, pull_request = git.of(shared.git, terminal)
  return pull_request and pull_request.state or ""
end

local function remember_chats(terminals)
  shared.store.ready = ready.follow(shared.looks, shared.store.ready, terminals, pull_request_state)
  shared.ended = chats.ended(shared.store, chats.follow(shared.store, terminals))
  store.save(shared.store)
end

-- A read may wait on a far machine it hears of for the first time; one that failed never ends.
local GIVE_UP_AFTER = 30

local function looks_different()
  shared.version = shared.version + 1
end

local function is_reading()
  return shared.reading_since ~= nil and rex.time.now() - shared.reading_since < GIVE_UP_AFTER
end

local function refresh()
  if is_reading() then return end
  shared.reading_since, shared.read_again = rex.time.now(), false
  local found = server.read(shared.ears)
  work.name_chats(shared, found.terminals)
  server.name_sessions(found)
  found.projects = rows.in_order(shared.store.projects, found.sessions)
  shared.store.projects = found.projects
  remember_chats(found.terminals)
  work.ask(shared, found.terminals)
  servers.ask(shared.servers, found.terminals, shared.machines)
  servers.add(shared, found.terminals)
  note_changes(found.terminals)
  note_focus(found)
  popup.follow_focus(shared.popup, found.windows)
  tools.follow_focus(shared.tools_seen, found.windows)
  shared.sessions, shared.projects, shared.windows, shared.terminals = found.sessions, found.projects, found.windows, found.terminals
  looks_different()
  -- At once: a key pressed in a session just started finds the tree through its keeper.
  windows.add_keepers(shared.widths, found.sessions)
  note_trees(found.windows)
  greet_or_close()
  tabs.open_requested(shared, windows.held_share(shared.widths))
  reports.pass(shared)
  linear.write_world(shared)
  shared.reading_since, shared.reads = nil, shared.reads + 1
  if shared.read_again then rex.after(0, refresh) end
end

-- One under way may have begun before what is to be read.
local function read_anew()
  shared.read_again = is_reading()
  refresh()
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
    read_anew()
  end)
end

local redraw_if_changed

-- The tab a terminal is in.
local function window_with(block)
  if window_of(block) then return window_of(block) end
  for _, window in ipairs(shared.windows) do
    for _, terminal in ipairs(window.terminals) do
      if terminal == block then return window end
    end
  end
  return nil
end

local MET_WITHIN = 5

-- A key may follow at once on the pane that just opened: it waits until that was read. Not read here, as Rex refuses a
-- block's method some of the questions.
local function meet(block)
  if window_with(block) then return end
  local asked_at, enough = rex.time.now(), shared.reads + (is_reading() and 2 or 1)
  rex.after(0, read_anew)
  while not window_with(block) and shared.reads < enough and rex.time.now() - asked_at < MET_WITHIN do rex.sleep(0.02) end
end

-- The terminal in focus in a tab, or the last that was while the tree itself or a file browser has it.
local function in_focus(focused)
  local window = window_with(focused)
  if not window or shared.terminal_named(focused) then return focused end
  return shared.last_terminal[window.id] or focused
end

local function is_listed(project)
  if project == rows.NO_PROJECT then return true end
  for _, name in ipairs(shared.projects) do
    if name == project then return true end
  end
  return false
end

-- One project is open at a time, as in herdr: the one its tab was in at first, until another is opened. It stays open
-- when the chat moves out of it.
local function open_project(tree, here)
  if tree.opened == false or tree.opened and is_listed(tree.opened) then return tree.opened end
  local terminal = shared.terminal_named(here)
  tree.opened = terminal and terminal.project
  return tree.opened
end

-- The tree in a terminal's tab.
local function tree_beside(block)
  local window = window_with(block)
  return window and trees[window.sidebar]
end

local function rows_for(focused)
  local here, tree = in_focus(focused), tree_beside(focused)
  return rows.build(shared, { here = here, open = tree and open_project(tree, here), toggled = shared.toggled })
end

-- Every tab has a tree of its own, so the one arrived at takes after the one left. A chat in no project leaves open what was.
local function take_after(tree, left, project)
  tree.opened = project
  if not left then return end
  if project == rows.NO_PROJECT then tree.opened = open_project(left, in_focus(left.id)) end
  tree.top, tree.first_card = left.top, left.first_card
end

-- As long as an app may take to size a tree it never showed.
local REVEALS_FOR = 1

-- Whoever goes to a chat finds it unfolded there, in a tree drawn before the app shows it. from: the terminal left, or nil.
function shared.arrive(from, terminal)
  ready.go(shared.looks, shared.store.ready, from, terminal.block)
  ready.mark(shared.store.ready, shared.terminals)
  note_changes(shared.terminals)
  if rows.group(terminal) ~= "shell" then shared.toggled[rows.state_key(terminal.project, rows.group(terminal))] = nil end
  looks_different()
  local tree = tree_beside(terminal.block)
  if not tree then return end
  take_after(tree, from and tree_beside(from), terminal.project)
  tree.reveals, tree.reveals_until = terminal.block, rex.time.now() + REVEALS_FOR
  redraw_if_changed(tree)
end

local function go_to(tree, terminal)
  actions.go_to(shared, window_of(tree.id), terminal)
end

local function fold_or_unfold(tree, row)
  if row.kind == "project" then tree.opened = row.closed and row.project
  else shared.toggled[row.key] = not shared.toggled[row.key] end
end

local function go_to_row(tree, row)
  go_to(tree, row.terminal)
end

local function resume(tree, row)
  actions.resume(shared, window_of(tree.id), row.chat)
end

-- A project's heading is its main chat; without one it only folds, and one with nothing in it asks where to start that.
local function go_to_project(tree, row)
  if row.main_ended then actions.resume(shared, window_of(tree.id), row.main_ended)
  elseif row.is_empty then actions.new_main_chat(shared, window_of(tree.id), row.project)
  elseif not row.terminal then fold_or_unfold(tree, row)
  else
    tree.opened = row.project
    go_to(tree, row.terminal)
  end
end

local function nothing() end

-- Where a menu opens: beside the tree or the panel, by the line clicked. In shares of the tab, for so many items.
local MENU_WIDTH = 40

local function bounds_at(tree, y)
  local share = windows.share_of(window_of(tree.id).layout, tree.id) or names.FIRST_SHARE
  return function(items)
    local height = math.min((items + 2) / tree.height, 0.9)
    local width = math.min(MENU_WIDTH * share / tree.width, 0.95 - share)
    return { tree.panel and 1 - share - width or share, math.min((y - 1) / tree.height, 1 - height), width, height }
  end
end

-- What a click on a line of the foot does.
local ON_FOOT = {
  nothing = nothing,
  fold = function(_, key) shared.toggled[key] = not shared.toggled[key] end,
  open = function(tree, url) actions.open_url(window_of(tree.id), url) end,
  review = function(tree, place) actions.open_review(shared, window_of(tree.id), place.chat, place.folder) end,
  open_server = function(tree, server) actions.open_server(shared, window_of(tree.id), server.terminal, server.port) end,
  reviews = function(tree, _, y)
    local pull_requests = foot.to_look_at(shared.shelves.told)
    actions.pick_pull_request(shared, window_of(tree.id), pull_requests, bounds_at(tree, y)(#pull_requests))
  end,
  accounts = function() shelves.show_accounts(shared.shelves, not shared.shelves.all_accounts) end,
  sign_in = function() shelves.sign_in(shared.shelves) end,
}

local ON_ROW = {
  top = nothing, projects = nothing,
  project = go_to_project, no_project = fold_or_unfold, state = fold_or_unfold, inbox = fold_or_unfold,
  chat = go_to_row, shell = go_to_row, card = go_to_row, ended = resume,
  foot = function(tree, row, y) ON_FOOT[row.does](tree, row.about, y) end,
}

local function open_menu(tree, line, y)
  local window = window_of(tree.id)
  local items, lines = menu.items(shared, window, line.row), {}
  if #items == 0 then return end
  for i, item in ipairs(items) do lines[i] = i .. "\t" .. item[1] end
  popup.ask(shared.popup, window, { "menu", table.concat(lines, "\n"), bounds = bounds_at(tree, y)(#items) }, function(answer)
    items[tonumber(answer)][2]()
    looks_different()
  end)
end

-- Of the first of its rows in view; nil when it has none, as in a folded project.
local function line_with(tree, terminal)
  for y = 1, tree.height do
    local row = tree.lines and tree.lines[y] and tree.lines[y].row
    if row and row.terminal and row.terminal.block == terminal.block then return y end
  end
  return nil
end

-- By key: beside its row, as a click there opens it.
local function open_menu_of(tree, terminal)
  open_menu(tree, { row = { kind = "chat", terminal = terminal } }, line_with(tree, terminal) or math.floor(tree.height / 3))
end

-- As it is now: what was read may be older.
local function has_focus(tree, window)
  for _, tab in ipairs((rex.session.view{ session_id = window.session } or {}).windows or {}) do
    if tab.window_id == window.id then return tab.focused_block_id == tree.id end
  end
  return false
end

-- The chat beside the tree has the keys; the tree gets the focus only by a click.
local function give_focus_back(tree)
  local window = window_of(tree.id)
  local terminal = window and (shared.last_focused[window.id] or window.terminals[1])
  if terminal and not shared.popup.open and has_focus(tree, window) then rex.session.focus_block{ session_id = window.session, block_id = terminal } end
end

local function app_does(action)
  return function(tree)
    give_focus_back(tree)
    actions.ask_app(window_of(tree.id), action)
  end
end

local function narrow_or_widen()
  windows.narrow_or_widen(shared.widths, shared.windows)
  changed()
end

local function show_or_hide_panel()
  shared.store.panel_hidden = not shared.store.panel_hidden
  changed()
end

local function search_in(window)
  actions.search(shared, window, function(terminal) actions.go_to(shared, window, terminal) end)
end

local ON_BUTTON = {
  search = function(tree) search_in(window_of(tree.id)) end, commands = app_does("client.palette.toggle"),
  add_machine = app_does("client.host.add"), settings = app_does("client.settings"),
  narrow_or_widen = narrow_or_widen,
  hide_panel = show_or_hide_panel,
  open_proxy = function(tree) actions.open_url(window_of(tree.id), shelves.PROXY_PAGE) end,
  new_loose_chat = function(tree) actions.new_chat(shared, window_of(tree.id), rows.NO_PROJECT) end,
  new_project = function(tree) actions.new_project(shared, window_of(tree.id)) end,
  new_chat = function(tree, line) actions.new_chat(shared, window_of(tree.id), line.row.project) end,
  fold = function(tree, line) fold_or_unfold(tree, line.row) end,
  menu = open_menu,
  reviewed = function(_, line) ready.dismiss(shared.store.ready, line.row.terminal.block) changed() end,
  open_pull_request = function(tree, line) actions.open_pull_request(shared, window_of(tree.id), line.row.terminal) end,
  review = function(tree, line) actions.open_review(shared, window_of(tree.id), line.row.terminal) end,
  open_ports = function(tree, line, y) actions.open_ports(shared, window_of(tree.id), line.row.terminal, bounds_at(tree, y)) end,
}

local function click(tree, line, x, y)
  local on_button = ON_BUTTON[draw.button_at(line, x, tree.width)]
  if on_button then on_button(tree, line, y) else ON_ROW[line.row.kind](tree, line.row, y) end
  looks_different()
end

local function line_at(tree, y)
  local line = tree.lines and tree.lines[y]
  return line and line.row and line
end

local MOVE = {
  chat = function(row, project) actions.move(shared, row.terminal, project) end,
  shell = function(row, project) actions.move(shared, row.terminal, project) end,
  ended = function(row, project) row.chat.project = project end,
}

-- The project a dragged chat would go to if let go here.
local function drop_target(tree, y)
  local line, dragged = line_at(tree, y), tree.pressed and tree.pressed.line.row
  return line and dragged and MOVE[dragged.kind] and line.row.project ~= dragged.project and line.row.project or nil
end

local DOUBLE_CLICK_WITHIN = 0.5

local function is_on_edge(tree, x)
  return not tree.panel and x >= tree.width
end

-- A double click on the edge narrows or widens the tree, as in herdr. A single one is no click on the row there.
local function press_edge(tree, pressed_at)
  local is_second = pressed_at - tree.edge_pressed_at < DOUBLE_CLICK_WITHIN
  tree.edge_pressed_at = is_second and 0 or pressed_at
  if is_second then narrow_or_widen() end
end

local function press(tree, x, y)
  shared.pressed_at, tree.pressed = rex.time.now(), nil
  if is_on_edge(tree, x) then return press_edge(tree, shared.pressed_at) end
  local line = line_at(tree, y)
  tree.pressed = line and { line = line }
end

local function carry(tree, row)
  tree.carries = row ~= nil
  pane.carry(tree.id, row and draw.label(row, tree.width, { git_of = function(terminal) return git.of(shared.git, terminal) end }))
end

local function drag(tree, y)
  tree.drop_on = drop_target(tree, y)
  local row = tree.pressed and tree.pressed.line.row
  if row and MOVE[row.kind] and not tree.carries then carry(tree, row) end
end

-- A hand moves a little as it clicks, and a row has two lines.
local function is_same(row, line)
  local other = line and line.row
  local on, other_on = row.terminal or row.chat or {}, other and (other.terminal or other.chat) or {}
  return other and other.kind == row.kind and other.key == row.key and other.project == row.project and other.does == row.does and other_on.block == on.block
end

local function release(tree, x, y)
  local pressed, target = tree.pressed, drop_target(tree, y)
  tree.pressed, tree.drop_on = nil, nil
  if tree.carries then carry(tree, nil) end
  if not pressed then return end
  if target then
    MOVE[pressed.line.row.kind](pressed.line.row, target)
    give_focus_back(tree)
    changed()
  elseif is_same(pressed.line.row, line_at(tree, y)) then click(tree, pressed.line, x, y) end
end

local WHEEL_LINES = 3

-- way: 1 down, -1 up. The inbox goes a card at a time.
local function scroll(tree, y, way)
  tree.reveals = nil
  if y >= tree.inbox.from and y <= tree.inbox.to then tree.first_card = tree.first_card + way
  else tree.top = math.max(1, tree.top + way * WHEEL_LINES) end
end

-- The app may give the focus of a click that led to another session to the tree there, which is under the pointer by then.
local SAME_PRESS_WITHIN = 0.3

local function press_that_gave_focus(tree, x, y, pressed_at)
  if is_on_edge(tree, x) then press_edge(tree, pressed_at) end
  local line = x < tree.width and line_at(tree, y)
  if not line or math.abs(pressed_at - shared.pressed_at) < SAME_PRESS_WITHIN then return give_focus_back(tree) end
  shared.pressed_at, tree.pressed = pressed_at, { line = line }
end

local ON_REPORT = {
  ready = wake,
  focus = press_that_gave_focus,
  left = give_focus_back,
  press = press,
  drag = function(tree, _, y) drag(tree, y) end,
  release = release,
  menu = function(tree, _, y)
    local line = line_at(tree, y)
    if line then open_menu(tree, line, y) end
  end,
  up = function(tree, _, y) scroll(tree, y, -1) end,
  down = function(tree, _, y) scroll(tree, y, 1) end,
}

-- The tree scrolls between the row above it and what is below: the inbox and the foot. The inbox
-- folds when they would leave the tree no room.
local LEAST_ROOM = 8

local function scroll_into_view(tree, lines, room)
  local first, last
  for i, line in ipairs(lines) do
    local terminal = line.row and line.row.terminal
    if terminal and terminal.block == tree.reveals then first, last = first or i, i end
  end
  if first then tree.top = math.max(last - room + 1, math.min(tree.top, first)) end
end

-- Lines that stay above, those that scroll in the room left, and lines that stay below.
local function stacked(tree, above, lines, below)
  local room = tree.height - #above - #below
  if tree.reveals and rex.time.now() < tree.reveals_until then scroll_into_view(tree, lines, room) end
  tree.top = math.max(1, math.min(tree.top, #lines - room + 1))
  for i = 0, room - 1 do above[#above + 1] = lines[tree.top + i] or { spans = {} } end
  for _, line in ipairs(below) do above[#above + 1] = line end
  return above
end

-- Its work stays in view below the chats, unless that would leave them no room.
local function panel_lines(tree, context)
  local main = shared.terminal_named(in_focus(tree.id))
  if not main then return {} end
  local above, lines, below = panel.lines(shared, main.project, tree.width, context)
  if tree.height - #above - #below >= LEAST_ROOM then return stacked(tree, above, lines, below) end
  return stacked(tree, above, table.move(below, 1, #below, #lines + 1, lines), {})
end

local MOST_CARDS = 5

local function cards_in_view(tree, inbox)
  tree.first_card = math.max(1, math.min(tree.first_card, #inbox - MOST_CARDS + 1))
  return table.move(inbox, tree.first_card, math.min(#inbox, tree.first_card + MOST_CARDS - 1), 1, {})
end

local function tree_lines(tree, context)
  local here, inbox, inbox_lines = in_focus(tree.id), rows.inbox(shared, shared.store.pins), 0
  local cards = cards_in_view(tree, inbox)
  local function under(inbox_closed)
    local below = draw.inbox(cards, #inbox, inbox_closed, here, tree.width, context)
    inbox_lines = #below
    for _, line in ipairs(foot.lines{ state = shared.shelves, claimed = work.claimed(shared), toggled = shared.toggled, width = tree.width, now = context.now }) do
      below[#below + 1] = line
    end
    return below
  end
  local above, lines, below = draw.top(tree.width), draw.lines(rows_for(tree.id), tree.width, context), under(shared.toggled.inbox == true)
  if tree.height - #above - #below < LEAST_ROOM then below = under(true) end
  local first = tree.height - #below + 1
  tree.inbox = { from = first, to = first + inbox_lines - 1 }
  return stacked(tree, above, lines, below)
end

-- A tree nobody touches, with nothing at work, is drawn again only for the minute it shows.
local function to_draw_from(tree, now)
  local moment = shared.animated and shared.tick or "minute " .. math.floor(now / 60)
  return table.concat({ shared.version, moment, tree.drop_on or "", tree.top, tree.first_card }, ":")
end

-- A strip has no room for one, and the project panel nowhere to put it.
local function show_tips(tree)
  if not tree.shows_tips or tree.panel then return end
  local tips = tree.width < look.NARROWER_THAN and {} or draw.tips(tree.lines, tree.width)
  if table.concat(tips) == tree.tips then return end
  tree.tips = table.concat(tips)
  pane.set_tips(tree.id, tips)
end

function redraw_if_changed(tree)
  local now = rex.time.now()
  if not tree.ready or tree.width == 0 or to_draw_from(tree, now) == tree.drawn_from then return end
  tree.lines = (tree.panel and panel_lines or tree_lines)(tree, {
    tick = shared.tick, now = now, changed_at = shared.changed_at, pins = shared.store.pins, machines = shared.machines,
    beside = shared.beside, group = rows.group, git_of = function(terminal) return git.of(shared.git, terminal) end,
  })
  -- Not from before it was drawn: a tree scrolled past its end went back to it.
  tree.drawn_from = to_draw_from(tree, now)
  local screen = draw.screen(tree.lines, tree.width, tree.height, tree.drop_on)
  pane.show(tree.id, tree.shown, screen)
  tree.shown = screen
  show_tips(tree)
end

local function follow_title(tree)
  local terminal = shared.terminal_named(in_focus(tree.id))
  local title = terminal and terminal.title
  if not tree.ready or not title or title == "" or title == tree.title then return end
  tree.title = title
  pane.set_title(tree.id, title)
end

local function redraw_all()
  for _, tree in pairs(trees) do
    follow_title(tree)
    redraw_if_changed(tree)
  end
end

-- Only a project's main chat has the panel, as in herdr.
local function wants_panel(window)
  if shared.store.panel_hidden then return false end
  for _, block in ipairs(window.terminals) do
    local terminal = shared.terminal_named(block)
    if terminal and shared.main[terminal.project] == block then return true end
  end
  return false
end

-- What init.lua's keys ask, by the terminal in focus.
local Keeper = rex.block_type{ name = names.KEEPER, title = "Tree" }

-- The app of the key goes there itself, so only what is known of it changes here.
local function gone_to(args, terminal)
  if not terminal then return {} end
  shared.arrive(args.focused and in_focus(args.focused), terminal)
  changed()
  return { terminal = terminal }
end

local function first_of(project)
  if shared.main[project] and shared.terminal_named(shared.main[project]) then return shared.terminal_named(shared.main[project]) end
  for _, terminal in ipairs(shared.terminals) do
    if terminal.project == project then return terminal end
  end
  return nil
end

-- Round the end, past those without a terminal.
local function step_project(terminal, by)
  local projects, at = rows.projects(shared), by > 0 and 0 or 1
  for i, name in ipairs(projects) do
    if terminal and name == terminal.project then at = i end
  end
  for offset = 1, #projects do
    local found = first_of(projects[(at + by * offset - 1) % #projects + 1])
    if found then return found end
  end
  return nil
end

local GO = {
  step = function(args) return rows.step(rows_for(args.focused), args.by) end,
  step_inbox = function(args) return rows.step_inbox(rows.inbox(shared, shared.store.pins), in_focus(args.focused), args.by) end,
  next_waiting = function(args) return rows.next_waiting(rows.build(shared, { here = in_focus(args.focused), toggled = {}, nothing_folded = true })) end,
  latest_waiting = function() return rows.latest_waiting(shared) end,
  project = function(args) return first_of(rows.projects(shared)[args.by]) end,
  step_project = function(args) return step_project(shared.terminal_named(in_focus(args.focused)), args.by) end,
}

-- What is asked of the terminal in focus, in its tab.
local ON_FOCUSED = {
  search = search_in,
  past_sessions = function(window, terminal)
    past.open(shared, window, terminal, function(running) go_to(trees[window.sidebar], running) end)
  end,
  new_chat = function(window, terminal) actions.new_chat(shared, window, terminal.project) end,
  new_shell = function(window, terminal) actions.new_shell(shared, window, terminal.project) end,
  show_or_hide_panel = show_or_hide_panel,
  new_project = function(window) actions.new_project(shared, window) end,
  rename_project = function(window, terminal) actions.ask_new_name(shared, window, terminal.project) end,
  pin = function(_, terminal) actions.pin_or_unpin(shared, terminal.block) end,
  review = function(window, terminal) actions.open_or_close_review(shared, window, terminal) end,
  answer_notes = function(_, terminal) actions.answer_notes(shared, terminal) end,
  pull_request = function(window, terminal) actions.open_pull_request(shared, window, terminal) end,
  pick_worktree = function(window, terminal) actions.pick_worktree(shared, window, terminal) end,
  remove_worktree = function(window, terminal) actions.remove_worktree(shared, window, terminal, false) end,
  close_worktree = function(window, terminal) actions.remove_worktree(shared, window, terminal, true) end,
  files = function(window, terminal) actions.open_or_close_files(shared, window, terminal) end,
  issue = function(window, terminal) actions.open_issue(shared, window, terminal) end,
  issues = function(window, terminal) linear.open(shared, window, terminal) end,
  issue_beside = function(_, terminal) linear.open_beside(terminal) end,
  prefix_keys = function(window, terminal) prefix.open(shared, window, terminal) end,
  menu = function(window, terminal) open_menu_of(trees[window.sidebar], terminal) end,
}

Keeper.methods = {
  go = {
    description = "Where a key goes: step, step_inbox, next_waiting, latest_waiting, project or step_project",
    args = { to = "string", by = "integer?", focused = "string?" },
    run = function(_, args)
      meet(args.focused)
      return gone_to(args, GO[args.to](args))
    end,
  },
  ask = {
    description = "Does something with the terminal in focus",
    args = { what = "string", focused = "string?" },
    run = function(_, args)
      meet(args.focused)
      local block = in_focus(args.focused)
      local window, terminal = window_with(block), shared.terminal_named(block)
      if window and terminal then ON_FOCUSED[args.what](window, terminal) end
      looks_different()
    end,
  },
  here = {
    description = "The terminal in focus: where it is, whether in a worktree, how its chat is brought back, and the tree's share of a new tab",
    args = { focused = "string?" },
    run = function(_, args)
      meet(args.focused)
      local terminal = shared.terminal_named(in_focus(args.focused)) or {}
      return { host = terminal.host, cwd = terminal.folder, block = terminal.block, window = terminal.window, resume = work.command_of(shared, terminal), state = terminal.state, title = terminal.title,
        in_worktree = terminal.folder ~= nil and git.is_worktree(git.of(shared.git, terminal)),
        tree_share = windows.held_share(shared.widths) }
    end,
  },
  toggle = {
    description = "Narrows every tree to a strip, or widens it again",
    args = { focused = "string?" },
    run = narrow_or_widen,
  },
}

heard.listen(shared.ears, changed)
reports.listen(shared.store)
panes.follow_neovim()
clicked.listen(shared)
linear.listen()
pane.listen(function(block, what, x, y, pressed_at)
  local tree = trees[block]
  if what == "ready" and not tree then ready_early[block] = x end
  if not tree or not ON_REPORT[what] then return end
  ON_REPORT[what](tree, x, y, pressed_at)
  redraw_if_changed(tree)
end)
popup.listen(shared.popup, function(window)
  rex.session.focus_block{ session_id = window.session, block_id = shared.last_focused[window.id] }
end)
rex.on("terminal.size_changed", function(_, event)
  local tree = trees[event.block_id]
  if not tree then return end
  measure(tree, event)
  redraw_if_changed(tree)
  changed()
end)
for _, event in ipairs({ "session_view_changed", "session_created", "session_destroyed", "session_label_changed" }) do
  rex.on(event, changed)
end
rex.after(0, function()
  rex.session.attach_all{ event_scope = "session" }
  shared.machines = server.machines()
  past.ask_machines(shared)
  refresh()
  popup.close_leftovers(shared.windows)
  -- After a restart nothing may change for a while, and widths are seen to only once something does.
  changed()
end)
-- For what no event tells, such as a machine that goes away.
rex.every(3, refresh)
rex.every(1, greet_or_close)
rex.every(1, function()
  shelves.ask(shared.shelves, server.with_ssh(shared.machines))
  background.take_answers(shared.underway)
  servers.take_answers(shared.servers)
  local told = shelves.take_answers(shared.shelves)
  if work.take_answers(shared) or told then looks_different() end
end)
rex.every(0.25, redraw_all)
rex.every(1, function()
  if rex.time.now() < shared.settles_at then
    windows.keep(shared.widths, shared, wants_panel)
    shared.store.width, shared.store.tab_columns = shared.widths.width, shared.widths.tab_columns
  end
end)
rex.every(0.5, function() shared.tick = shared.tick + 1 end)
