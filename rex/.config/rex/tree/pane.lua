-- The tree's pane in each tab: a terminal that runs pane.pl. The plugin writes to it what it shows, and it
-- reports what the mouse does as status records.
local names = require("tree.names")

local M = {}

local ESCAPE = "\27"

local function write(block, text)
  names.ask(block, "write", { data = ESCAPE .. "_" .. text .. ESCAPE .. "\\" })
end

-- The script or program that runs in the pane; nil while it starts. A Mac may start it through another, login.
function M.program(block)
  local runs = names.ask(block, "process").foreground
  return runs and (runs.script or runs.name)
end

-- Asks for a "ready", which the pane also reports when it starts.
function M.greet(block)
  write(block, "?")
end

-- The tab wears the title of the pane in focus: with the chat's own it doesn't change when a click gives the tree the focus.
function M.set_title(block, title)
  write(block, "title " .. title:gsub("%c", ""))
end

-- lines: as draw.screen makes them. Writes only those that differ from those shown.
function M.show(block, shown, lines)
  local changed = {}
  for y, line in ipairs(lines) do
    if line ~= shown[y] then changed[#changed + 1] = y .. "\31" .. line end
  end
  if #changed > 0 then write(block, table.concat(changed, "\30")) end
end

-- tips: as draw.tips makes them.
function M.set_tips(block, tips)
  write(block, "tips " .. table.concat(tips, "\30"))
end

-- label: what goes along with the mouse while a chat is dragged (draw.label); nil once it was let go.
function M.carry(block, label)
  write(block, "carry " .. (label and label.width .. "\31" .. label.text or ""))
end

-- on_report(block, what, x, y, pressed_at). what: ready, focus (the press that gave it focus, the mouse pressed at
-- pressed_at; x is 1 of a ready one that can show tips), left (it has no use for the focus any more), press, drag, release, menu (the right button), up or down.
function M.listen(on_report)
  rex.on("terminal.program_status_changed", function(_, event)
    local what, x, y, ago = (event.id or ""):match("^tree%-pane/(%a+)/(%d+)/(%d+)/(%d+)$")
    if what then on_report(event.block_id, what, tonumber(x), tonumber(y), rex.time.now() - tonumber(ago) / 1000) end
  end)
end

return M
