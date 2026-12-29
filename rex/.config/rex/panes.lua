-- ctrl+h/j/k/l move between panes, and through Neovim's own splits on the way; ctrl+shift and an arrow moves a border.
-- Others swap a pane with the one beside it, go round the panes, or to the last one and back, past the tree and the
-- project panel.
local tree = require("tree.names")

local M = {}

-- Rects are shares of the tab, rounded.
local TOUCHING = 0.002

local function active_window(session)
  local view = rex.session.view{ session_id = session } or {}
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == view.active_window_id then return window end
  end
  return nil
end

local function add_panes(node, panes)
  if node.block_id then
    panes[node.block_id] = { x = node.rect[1], y = node.rect[2], width = node.rect[3], height = node.rect[4] }
    return
  end
  add_panes(node.split.before, panes)
  add_panes(node.split.after, panes)
end

local function panes_in(window)
  local panes = {}
  for _, layer in ipairs(window.layers or {}) do
    if layer.kind == "tiled" and layer.layout then add_panes(layer.layout, panes) end
  end
  return panes
end

local function side_by_side(a, b)
  return a.y < b.y + b.height - TOUCHING and b.y < a.y + a.height - TOUCHING
end

local function one_above_other(a, b)
  return a.x < b.x + b.width - TOUCHING and b.x < a.x + a.width - TOUCHING
end

local LIES = {
  left = function(other, here) return other.x < here.x - TOUCHING and side_by_side(other, here) end,
  right = function(other, here) return other.x > here.x + TOUCHING and side_by_side(other, here) end,
  up = function(other, here) return other.y < here.y - TOUCHING and one_above_other(other, here) end,
  down = function(other, here) return other.y > here.y + TOUCHING and one_above_other(other, here) end,
}

-- Between the pane and another that way, and where that one starts across it.
local APART = {
  left = function(other, here) return here.x - other.x - other.width, other.y end,
  right = function(other, here) return other.x - here.x - here.width, other.y end,
  up = function(other, here) return here.y - other.y - other.height, other.x end,
  down = function(other, here) return other.y - here.y - here.height, other.x end,
}

-- The nearest pane that way, the first of those as near; nil without one. The tree and the project panel are for clicks and
-- have no keys of their own, so they are never it.
local function neighbour(window, block, direction)
  local panes, sidebar, panel = panes_in(window), tree.sidebar_in(window), tree.panel_in(window)
  local here, nearest, nearest_gap, nearest_start = panes[block], nil, nil, nil
  if not here then return nil end
  for other, rect in pairs(panes) do
    if other ~= sidebar and other ~= panel and LIES[direction](rect, here) then
      local gap, start = APART[direction](rect, here)
      if not nearest or gap < nearest_gap - TOUCHING or gap < nearest_gap + TOUCHING and start < nearest_start then
        nearest, nearest_gap, nearest_start = other, gap, start
      end
    end
  end
  return nearest
end

-- Rex's own pane.move knows nothing of the tree.
function M.swap(session, block, direction)
  local window = active_window(session)
  local other = window and neighbour(window, block, direction)
  if other then rex.session.swap_blocks{ session_id = session, block_id = block, other_block_id = other } end
end

local function add_blocks(node, blocks)
  if node.block_id then blocks[#blocks + 1] = node.block_id return end
  add_blocks(node.split.before, blocks)
  add_blocks(node.split.after, blocks)
end

-- The tab's own panes, as they are laid out.
local function own_panes(window)
  local blocks, own = {}, {}
  for _, layer in ipairs(window.layers or {}) do
    if layer.kind == "tiled" and layer.layout then add_blocks(layer.layout, blocks) end
  end
  for _, block in ipairs(blocks) do
    if block ~= tree.sidebar_in(window) and block ~= tree.panel_in(window) then own[#own + 1] = block end
  end
  return own
end

-- Round the end. The tree would hand the focus back to the pane it came from.
function M.go_to_next(session, block)
  local window = active_window(session)
  local panes = window and own_panes(window) or {}
  for i, pane in ipairs(panes) do
    if pane == block then rex.session.focus_block{ session_id = session, block_id = panes[i % #panes + 1] } end
  end
end

-- Answers whether it moved.
local function go(session, block, direction)
  local window = active_window(session)
  if not window or window.focused_block_id ~= block or not neighbour(window, block, direction) then return false end
  local _, problem = rex.session.focus_direction{ session_id = session, direction = direction, wrap = false }
  if problem then error(problem, 0) end
  return true
end

local function first_block(node)
  return node.block_id or first_block(node.split.before)
end

local function holds(node, block)
  return node.block_id == block or node.split ~= nil and (holds(node.split.before, block) or holds(node.split.after, block))
end

-- The nearest split around a block with a border that moves this way. The tree's own keeps its width.
local function split_around(node, block, kind, sidebar)
  local split = node.split
  if not split then return nil end
  local inner = split_around(holds(split.before, block) and split.before or split.after, block, kind, sidebar)
  if inner then return inner end
  return split.direction == kind and split.before.block_id ~= sidebar and split or nil
end

local RESIZES = {
  left = { "horizontal", -0.03 }, right = { "horizontal", 0.03 }, up = { "vertical", -0.03 }, down = { "vertical", 0.03 },
}

-- Answers whether there was a border to move.
local function resize(session, block, direction)
  local window = active_window(session)
  for _, layer in ipairs(window and window.layers or {}) do
    if layer.kind == "tiled" and layer.layout and holds(layer.layout, block) then
      local kind, by = RESIZES[direction][1], RESIZES[direction][2]
      local split = split_around(layer.layout, block, kind, tree.sidebar_in(window))
      if not split then return false end
      rex.session.resize_pane{
        session_id = session, direction = kind, ratio = math.max(0.05, math.min(split.ratio + by, 0.95)),
        before_block_id = first_block(split.before), after_block_id = first_block(split.after),
      }
      return true
    end
  end
  return false
end

local function is_ours(place)
  for _, block in ipairs((rex.session.list_blocks{ session_id = place.session_id } or {}).blocks or {}) do
    if block.block_id == place.block_id then return tree.is_ours(block) end
  end
  return false
end

local MOST_STEPS = 20

-- To the pane in focus before this one, in any tab or session; asked there, back to this one. Answers where it is:
-- { session_id, window_id, block_id }, nil without one. Each step back moves the focus.
function M.go_to_last(session, block)
  local cursor
  for _ = 1, MOST_STEPS do
    local place = rex.call("server.focus_history.reverse", { cursor = cursor }) or {}
    if not place.reversed then break end
    if place.block_id ~= block and not is_ours(place) then return place end
    cursor = place.cursor
  end
  rex.session.focus_block{ session_id = session, block_id = block }
  return nil
end

local function runs_neovim(session, block)
  local process = rex.call("block.method", { session_id = session, block_id = block, method = "process", args = {} }) or {}
  return (process.foreground or {}).name == "nvim"
end

-- What a key does that may be meant for the program in the pane: false says it is, true that it was done.
M.UNLESS_NEOVIM = {
  focus_pane = function(session, block, direction) return not runs_neovim(session, block) and go(session, block, direction) end,
  resize_pane = function(session, block, direction) return not runs_neovim(session, block) and resize(session, block, direction) end,
}

-- For the plugin: init.lua hears no events.
function M.follow_neovim()
  -- Neovim says so when it has no split that way (nvim/lua/config/rex.lua). It may run on another machine, whose
  -- rex command doesn't reach this server, but its terminal does.
  rex.on("terminal.program_status_changed", function(ctx, event)
    local what, direction = (event.id or ""):match("^neovim%-(%a+)/(%a+)$")
    if not LIES[direction] then return end
    if what == "edge" then go(ctx.session_id, event.block_id, direction)
    elseif what == "resize" then resize(ctx.session_id, event.block_id, direction) end
  end)
end

return M
