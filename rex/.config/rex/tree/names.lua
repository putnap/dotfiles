-- What init.lua and the plugin, two processes, both need to know about a tab's shape.
local M = {}

M.SHELL = "com.superlogical.terminal.shell"
M.SIDEBAR = "dev.putna.tree.sidebar"
-- A new tab's share for the tree until windows.lua sets its width in columns.
M.FIRST_SHARE = 0.12

function M.sidebar_in(window)
  for _, layer in ipairs(window.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if block.flavor == M.SIDEBAR then return block.block_id end
    end
  end
  return nil
end

function M.beside_sidebar(terminal)
  local shell = { flavor = M.SHELL, host = terminal.host, options = { cwd = terminal.cwd, command = terminal.command } }
  return { split = {
    direction = "horizontal", ratio = M.FIRST_SHARE,
    before = { block = { flavor = M.SIDEBAR } },
    after = { block = shell },
  } }
end

return M
