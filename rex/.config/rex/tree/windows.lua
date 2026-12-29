-- Keeps the tree in every tab, at one width. Rex has no sidebar a plugin can draw in, so each tab holds its own.
-- Every session also has a keeper (names.lua).
local names = require("tree.names")
local rows = require("tree.rows")

local M = {}

-- In columns. Rex draws no pane narrower than 18 or so, whatever is asked.
M.WIDE = 44
local NARROW = 18
-- What a pane has beside its text, in pixels: Rex's own padding and the line between two panes. SPARE: what is left of the
-- width when no whole column fits any more, on average.
local EDGES, SPARE = 19, 4
-- The edges in columns, and a pixel or two so that a pane never comes out a column short.
local EDGE_COLUMNS = 2.6
-- Far less than a pixel: a drag moves by one at least.
local SAME_SHARE = 0.00001

-- width: what every tree is held at, in columns; a drag changes it. tab_columns: how many of those the app's tabs are wide.
-- Every tab has the same share of it: worked out tab by tab, rounding made the tree jump on the way from one to the next.
-- held: { window = the share its tree was last seen to have as asked }. read, settled: { window = its columns at the last read, and as last taken for true }.
-- empty: { session = true } of those then without a tab. kept: { session = true } of those given a keeper. added: { window = when it was given its tree }.
function M.new_state(width, tab_columns)
  return { width = width, tab_columns = tab_columns, narrow = false, held = {}, read = {}, settled = {}, empty = {}, kept = {}, added = {} }
end

-- Text fills whole columns only, and Rex leaves the rest of the pane empty on the right.
local function in_whole_columns(width)
  return math.floor(width - EDGE_COLUMNS + 0.5) + EDGE_COLUMNS
end

-- The share every tree is to have; nil before an app has shown a tab, or in one too small for it.
function M.held_share(state)
  local share = state.tab_columns and (state.narrow and NARROW or in_whole_columns(state.width)) / state.tab_columns
  return share and share < 0.9 and share or nil
end

-- A pane's share of its tab's width.
function M.share_of(node, block)
  if node.block_id == block then return node.rect[3] end
  if not node.split then return nil end
  return M.share_of(node.split.before, block) or M.share_of(node.split.after, block)
end

local function first_block(node)
  return node.block_id or first_block(node.split.before)
end

-- What was read may be older than the tree a tab was just given.
local READ_WITHIN = 5

local function id_of(node)
  return node.block_id or node.split.split_id
end

local function was_just_added(state, window)
  local added = state.added[window.id]
  return added and rex.time.now() - added < READ_WITHIN
end

-- Rex gives a new pane to whoever made it, and only its owner sizes it: that is for the app that shows it.
local function split_off(window, split)
  split.session_id, split.direction = window.session, "horizontal"
  local made = rex.session.new_split(split)
  if made then rex.session.disown_block{ session_id = window.session, block_ids = made.block_ids } end
end

local function add_sidebar(state, window)
  if was_just_added(state, window) then return end
  state.added[window.id] = rex.time.now()
  split_off(window, { side = "before", ratio = M.held_share(state) or names.FIRST_SHARE, anchor_id = id_of(window.layout), layout = names.tree_pane() })
end

local function set_share(window, share)
  rex.session.resize_pane{
    session_id = window.session, direction = "horizontal", ratio = share,
    before_block_id = window.sidebar, after_block_id = first_block(window.layout.split.after),
  }
end

local function tree_is_leftmost(window)
  local split = window.layout and window.layout.split
  return split and split.direction == "horizontal" and split.before.block_id == window.sidebar
end

-- Rex doesn't tell of a size when an app draws a pane as large as before a restart, so one not heard of is asked for.
local function pixels_of(terminals, block)
  for _, terminal in ipairs(terminals) do
    if terminal.block == block and terminal.pixels > 0 then return terminal.pixels end
  end
  return names.pixels(names.ask(block, "size"))
end

-- Rex's own default, of a terminal no app has drawn yet.
local function is_unseen(size)
  return size.columns == 80 and size.rows == 24 and #(size.desired or {}) == 0
end

-- Measured from both sides of the split: Rex won't draw the tree below its smallest pane, whatever its share.
-- In columns of the tree: each pane can be zoomed to a font size of its own. Nil before an app shows them.
local function measure(window, terminals)
  local size = names.ask(window.sidebar, "size")
  local cell = size.cell_width_px or 0
  local tree = names.pixels(size)
  local beside = first_block(window.layout.split.after)
  local next_to_it = pixels_of(terminals, beside)
  if tree == 0 or next_to_it == 0 or is_unseen(size) then return nil end
  local rest = (next_to_it + EDGES + SPARE) * (1 - M.share_of(window.layout, window.sidebar)) / M.share_of(window.layout, beside)
  return (tree + EDGES + SPARE + rest) / cell
end

-- In columns, as herdr's. A drag changes it for that tab.
local PANEL_WIDE = 52

-- Beside all but the tree. It waits until an app shows the tab, which tells how wide that is.
local function add_panel(state, window, terminals)
  local columns = measure(window, terminals)
  if was_just_added(state, window) or not columns then return end
  state.added[window.id] = rex.time.now()
  local beside_tree = window.layout.split.after
  local share = PANEL_WIDE / columns / (1 - M.share_of(window.layout, window.sidebar))
  if share < 0.6 then split_off(window, { side = "after", ratio = 1 - share, anchor_id = id_of(beside_tree), layout = names.panel_pane() }) end
end

-- Panes are measured in whole columns, so the same tab measures a little different with other panes in it.
local function is_other_size(columns, known)
  return math.abs(columns - known) > 0.03 * columns
end

-- While a window or pane is being resized its panes report their sizes one by one, so wait for two reads alike.
local function settled(state, window, columns)
  local before = state.read[window.id]
  state.read[window.id] = columns
  return columns and columns == before
end

-- The app resizes only the tab it shows. So a tab tells of a new size when its own changed, not when it differs from the others.
local function note_size(state, window, terminals)
  local columns = measure(window, terminals)
  if not columns then state.settled[window.id] = 0 end
  if not settled(state, window, columns) then return end
  local known = state.settled[window.id]
  if known and not is_other_size(columns, known) then return end
  state.settled[window.id] = columns
  if not state.tab_columns or known and is_other_size(columns, state.tab_columns) then state.tab_columns = columns end
end

local function note_drag(state, window)
  local before, share = state.held[window.id], M.share_of(window.layout, window.sidebar)
  if not before or not state.tab_columns or math.abs(share - before) <= SAME_SHARE then return end
  state.width, state.narrow = share * state.tab_columns, false
end

-- The tab as last read may still have the share it had, which is no drag: only one seen to be held can be dragged.
local function hold_width(state, window)
  local wanted = M.held_share(state)
  if not wanted then return end
  local is_held = math.abs(wanted - M.share_of(window.layout, window.sidebar)) <= SAME_SHARE
  state.held[window.id] = is_held and wanted or nil
  if not is_held then set_share(window, wanted) end
end

local function with_tree(windows)
  local found = {}
  for _, window in ipairs(windows) do
    if window.sidebar and tree_is_leftmost(window) then found[#found + 1] = window end
  end
  return found
end

local function hold_widths(state, windows)
  for _, window in ipairs(with_tree(windows)) do hold_width(state, window) end
end

local function keep_widths(state, windows, terminals)
  for _, window in ipairs(with_tree(windows)) do
    note_size(state, window, terminals)
    note_drag(state, window)
  end
  hold_widths(state, windows)
end

function M.narrow_or_widen(state, windows)
  state.narrow = not state.narrow
  hold_widths(state, windows)
end

local function sessions_in(project, sessions)
  local count = 0
  for _, session in ipairs(sessions) do
    if session.project == project then count = count + 1 end
  end
  return count
end

-- The last session of a project is the project.
local function holds_a_project(session, sessions)
  return session.project ~= rows.NO_PROJECT and sessions_in(session.project, sessions) == 1
end

-- A chat's session goes with its last tab. Seen empty twice, as one just made may not have its first tab yet.
local function close_empty(state, sessions)
  local empty = {}
  for _, session in ipairs(sessions) do
    if session.tabs == 0 then
      empty[session.id] = true
      if state.empty[session.id] and not holds_a_project(session, sessions) then
        rex.session.destroy{ session_id = session.id }
        break
      end
    end
  end
  state.empty = empty
end

-- One from before this plugin started knows only the methods there were then.
local function close_keepers(session)
  for _, block in ipairs((rex.session.list_blocks{ session_id = session } or {}).blocks or {}) do
    if block.flavor == names.KEEPER then rex.call("block.close", { session_id = session, block_id = block.block_id }) end
  end
end

function M.add_keepers(state, sessions)
  for _, session in ipairs(sessions) do
    if not state.kept[session.id] then
      state.kept[session.id] = true
      close_keepers(session.id)
      rex.session.new_block{ session_id = session.id, flavor = names.KEEPER }
    end
  end
end

local function keep_panel(state, window, terminals, wants_panel)
  if wants_panel and not window.panel then add_panel(state, window, terminals)
  elseif window.panel and not wants_panel then rex.call("block.close", { session_id = window.session, block_id = window.panel }) end
end

-- found: what server.lua read. wants_panel(window): whether the project panel belongs in it.
function M.keep(state, found, wants_panel)
  close_empty(state, found.sessions)
  keep_widths(state, found.windows, found.terminals)
  for _, window in ipairs(found.windows) do
    if window.sidebar and #window.terminals == 0 then
      rex.session.close_window{ session_id = window.session, window_id = window.id }
    elseif not window.sidebar and window.layout then
      add_sidebar(state, window)
    elseif tree_is_leftmost(window) then
      keep_panel(state, window, found.terminals, wants_panel(window))
    end
  end
end

return M
