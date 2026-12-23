-- Starts what chats ask for with rex-tab (agents/.local/bin/rex-tab): a session of its own in the chat's project,
-- on the chat's machine.
local names = require("tree.names")

local M = {}

-- The ids status records ask with. Any other text there is no request.
function M.requests_in(records)
  local ids = {}
  for _, record in ipairs(records or {}) do
    local id = (record.id or ""):match("^open%-tab/(%x+)$")
    if id and #id == 32 then ids[#ids + 1] = id end
  end
  return ids
end

local function start(terminal, id)
  local command = { "sh", "-c", 'exec "$HOME/.local/bin/rex-tab" --begin ' .. id }
  local _, problem = rex.session.create{
    label = terminal.project, initial_windows = { { layout = names.beside_sidebar{ host = terminal.host, command = command } } },
  }
  if problem then rex.log("warn", "tree: could not start what " .. terminal.title .. " asked for: " .. problem) end
end

-- opened: { id = true } of the requests met, which stay in the records until rex-tab sees its tab.
function M.open_requested(terminals, opened)
  for _, terminal in ipairs(terminals) do
    for _, id in ipairs(terminal.tab_requests) do
      if not opened[id] then
        opened[id] = true
        start(terminal, id)
      end
    end
  end
end

return M
