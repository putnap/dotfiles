-- A floating pane over the tab that asks something (popup.sh) and closes. Only the app's own keys can open Rex's
-- pickers, not a click in the tree.
local names = require("tree.names")

local M = {}

-- In the middle, unless a question says where.
local MIDDLE = { 0.25, 0.2, 0.5, 0.5 }

local function take(path)
  local text = names.text_of(path)
  os.remove(path)
  return text
end

-- One at a time. open: { block, window, file, on_answer, had_focus }.
function M.new()
  return { open = nil }
end

local function close(session, block)
  rex.call("block.close", { session_id = session, block_id = block })
end

-- Its question is dropped.
local function close_open(popup)
  local open = popup.open
  if not open then return end
  popup.open = nil
  os.remove(open.file)
  close(open.window.session, open.block)
end

-- question: { popup.sh's first word, those after the answer's file..., bounds, script = another than popup.sh }. on_answer(text) is called unless it was
-- closed without an answer.
function M.ask(popup, window, question, on_answer)
  close_open(popup)
  local file = os.tmpname()
  local command = { "/bin/bash", names.FOLDER .. "/" .. (question.script or "popup.sh"), question[1], file }
  for i = 2, #question do command[#command + 1] = question[i] end
  local made, problem = rex.session.new_layer{
    session_id = window.session, window_id = window.id, bounds = question.bounds or MIDDLE, focus = true,
    layout = { block = { flavor = names.SHELL, label = names.POPUP, options = { shell = "none", command = command } } },
  }
  if problem then rex.log("warn", "tree: could not ask: " .. problem) return end
  popup.open = { block = made.block_ids[1], window = window, file = file, on_answer = on_answer }
  rex.session.disown_block{ session_id = window.session, block_ids = made.block_ids }
end

-- Nobody is left to take the answers of those open when the plugin started.
function M.close_leftovers(windows)
  for _, window in ipairs(windows) do
    if window.popup then close(window.session, window.popup) end
  end
end

-- As a menu does, it goes when you turn to something else in its tab. One that is gone already may have an answer, which
-- block_closed takes.
function M.follow_focus(popup, windows)
  local open = popup.open
  for _, window in ipairs(open and windows or {}) do
    if window.focused == open.block then open.had_focus = true
    elseif window.popup == open.block and open.had_focus then return close_open(popup) end
  end
end

-- Rex keeps a pane whose program ended within half a second, which a quick answer does.
local function close_when_ended(popup)
  rex.on("terminal.child_exited", function(_, event)
    local open = popup.open
    if open and event.block_id == open.block then close(open.window.session, open.block) end
  end)
end

-- on_closed(window) is called first, answered or not.
function M.listen(popup, on_closed)
  close_when_ended(popup)
  rex.on("block_closed", function(_, event)
    local open = popup.open
    if not open or event.block_id ~= open.block then return end
    popup.open = nil
    on_closed(open.window)
    local answer = take(open.file)
    if answer ~= "" then open.on_answer(answer) end
  end)
end

return M
