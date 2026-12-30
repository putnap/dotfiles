-- What the keys after ctrl+\ do with the chat in focus, as herdr's: fork it, rename it, go to its terminal and back.
local tree = require("tree.names")

local M = {}

local function call(result, problem)
  if problem then error(problem, 0) end
  return result
end

local function type_into(block, text)
  call(rex.block(block):call("input", { parts = { { paste = text }, { key = "enter" } } }))
end

-- { host, cwd, command }: Claude goes on from the same conversation as another one.
function M.fork_of(here)
  if not here.resume then error("no Claude session in focus", 0) end
  local command = {}
  for i, word in ipairs(here.resume) do command[i] = word end
  command[#command + 1] = "--fork-session"
  return { host = here.host, cwd = here.cwd, command = command }
end

local SPLITS = {
  right = { direction = "horizontal", side = "after" }, left = { direction = "horizontal", side = "before" },
  down = { direction = "vertical", side = "after" }, up = { direction = "vertical", side = "before" },
}

-- As Rex's own best fit: across the longer side.
function M.best_split(here)
  local size = call(rex.block(here.block):call("size", {}))
  return size.columns * size.cell_width_px > size.rows * size.cell_height_px and "right" or "down"
end

-- where: right, left, down or up.
function M.beside(ctx, here, terminal, where)
  local split = SPLITS[where]
  local made = call(rex.session.new_split{
    session_id = ctx.session_id, anchor_id = here.block, direction = split.direction, side = split.side, focus = true,
    layout = { block = { flavor = tree.SHELL, host = terminal.host, options = { cwd = terminal.cwd, command = terminal.command } } },
  })
  call(rex.session.disown_block{ session_id = ctx.session_id, block_ids = made.block_ids })
end

-- Typed while Claude works or asks, the text would queue as a message or answer the question.
function M.rename(here)
  if here.state ~= "idle" and here.state ~= "done" then error("Claude is busy: rename it once it waits for you", 0) end
  local name = rex.ui.input{ title = "Rename the Claude session", placeholder = "Empty: Claude names it", value = here.title }
  if name and name ~= here.title then type_into(here.block, name == "" and "/rename" or "/rename " .. name) end
end

-- The next terminal of the chat's session, round the end; nil when it is the only one.
function M.next_terminal(ctx, here)
  local blocks, at = {}, nil
  for _, window in ipairs(call(rex.session.view{ session_id = ctx.session_id }).windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        if block.flavor == tree.SHELL and not tree.is_ours(block) then blocks[#blocks + 1] = block.block_id end
        if block.block_id == here.block then at = #blocks end
      end
    end
  end
  if #blocks < 2 or not at then return nil end
  return blocks[at % #blocks + 1]
end

return M
