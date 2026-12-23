-- ctrl+h/j/k/l move between panes, and through Neovim's own splits on the way.
local tree = require("tree.names")

local M = {}

local DIRECTIONS = { h = "left", j = "down", k = "up", l = "right" }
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

-- The tree is for clicks and has no keys of its own, so it is never moved into.
local function can_go(window, block, direction)
  local panes, sidebar = panes_in(window), tree.sidebar_in(window)
  local here = panes[block]
  if not here then return false end
  for other, rect in pairs(panes) do
    if other ~= sidebar and LIES[direction](rect, here) then return true end
  end
  return false
end

-- Answers whether it moved.
local function go(session, block, direction)
  local window = active_window(session)
  if not window or window.focused_block_id ~= block or not can_go(window, block, direction) then return false end
  local _, problem = rex.session.focus_direction{ session_id = session, direction = direction, wrap = false }
  if problem then error(problem, 0) end
  return true
end

local function runs_neovim(session, block)
  local process = rex.call("block.method", { session_id = session, block_id = block, method = "process", args = {} }) or {}
  return (process.foreground or {}).name == "nvim"
end

function M.bind_keys()
  for key, direction in pairs(DIRECTIONS) do
    -- false: the program in the pane gets the key.
    rex.bind("ctrl+" .. key, function(ctx)
      if runs_neovim(ctx.session_id, ctx.block_id) then return false end
      return go(ctx.session_id, ctx.block_id, direction)
    end)
  end
end

-- For the plugin: init.lua hears no events.
function M.follow_neovim()
  -- Neovim says so when it has no split that way (nvim/lua/plugins/smart-splits.lua). It may run on another
  -- machine, whose rex command doesn't reach this server, but its terminal does.
  rex.on("terminal.program_status_changed", function(ctx, event)
    local direction = (event.id or ""):match("^neovim%-edge/(%a+)$")
    if LIES[direction] then go(ctx.session_id, event.block_id, direction) end
  end)
end

return M
