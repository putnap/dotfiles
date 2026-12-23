-- Keeps the tree in every tab, at one width. Rex has no sidebar a plugin can draw in, so each tab holds its own.
local names = require("tree.names")

local M = {}

-- In columns. Rex stops at a smallest pane of about 20, so narrow is that.
local WIDE, NARROW = 40, 4
-- Shares this close are the same one, rounded.
local SAME_SHARE = 0.002

-- width: what every tree is held at; a drag changes it. shares: { window = its tree's share as last set or seen }.
-- totals: { window = its width in pixels at the last read }. empty: { session = true } of those then without a tab.
function M.new_state()
  return { width = WIDE, narrow = false, shares = {}, totals = {}, empty = {} }
end

local function share_of(node, block)
  if node.block_id == block then return node.rect[3] end
  if not node.split then return nil end
  return share_of(node.split.before, block) or share_of(node.split.after, block)
end

local function first_block(node)
  return node.block_id or first_block(node.split.before)
end

-- Rex gives a new pane to whoever made it, and only its owner sizes it: that is for the app that shows it.
local function add_sidebar(window)
  local made = rex.session.new_split{
    session_id = window.session, direction = "horizontal", side = "before", ratio = names.FIRST_SHARE,
    anchor_id = window.layout.block_id or window.layout.split.split_id,
    layout = { block = { flavor = names.SIDEBAR } },
  }
  if made then rex.session.disown_block{ session_id = window.session, block_ids = made.block_ids } end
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

local function pixels_of(terminals, block)
  for _, terminal in ipairs(terminals) do
    if terminal.block == block then return terminal.pixels end
  end
  return 0
end

-- Measured from both sides of the split: Rex won't draw the tree below its smallest pane, whatever its share.
-- In pixels, with the tree's cell: each pane can be zoomed to a font size of its own. Nil before an app shows them.
local function measure(window, terminals)
  local size = rex.block(window.sidebar):size{} or {}
  local cell = size.cell_width_px or 0
  local tree = (size.columns or 0) * cell
  local beside = first_block(window.layout.split.after)
  local rest = pixels_of(terminals, beside) * (1 - share_of(window.layout, window.sidebar)) / share_of(window.layout, beside)
  if tree == 0 or rest == 0 then return nil end
  return tree + rest, cell
end

-- While a window or pane is being resized its panes report their sizes one by one, so wait for two reads alike.
local function settled(state, window, total)
  local before = state.totals[window.id]
  state.totals[window.id] = total
  return total and total == before
end

local function was_dragged(state, window, share)
  local before = state.shares[window.id]
  return before and math.abs(share - before) > SAME_SHARE
end

local function keep_width(state, window, terminals)
  local total, cell = measure(window, terminals)
  if not settled(state, window, total) then return end
  local share = share_of(window.layout, window.sidebar)
  if was_dragged(state, window, share) then
    state.width, state.narrow = share * total / cell, false
  end
  local wanted = (state.narrow and NARROW or state.width) * cell / total
  if math.abs(wanted - share) > SAME_SHARE and wanted < 0.9 then
    set_share(window, wanted)
    share = wanted
  end
  state.shares[window.id] = share
end

local function sessions_in(project, sessions)
  local count = 0
  for _, session in ipairs(sessions) do
    if session.project == project then count = count + 1 end
  end
  return count
end

-- A chat's session goes with its last tab. The last session of a project stays: it is the project. Seen empty
-- twice, as one just made may not have its first tab yet.
local function close_empty(state, sessions)
  local empty = {}
  for _, session in ipairs(sessions) do
    if session.tabs == 0 then
      empty[session.id] = true
      if state.empty[session.id] and sessions_in(session.project, sessions) > 1 then
        rex.session.destroy{ session_id = session.id }
        break
      end
    end
  end
  state.empty = empty
end

-- found: what server.lua read.
function M.keep(state, found)
  close_empty(state, found.sessions)
  for _, window in ipairs(found.windows) do
    if window.sidebar and #window.terminals == 0 then
      rex.session.close_window{ session_id = window.session, window_id = window.id }
    elseif not window.sidebar and window.layout then
      add_sidebar(window)
    elseif tree_is_leftmost(window) then
      keep_width(state, window, found.terminals)
    end
  end
end

return M
