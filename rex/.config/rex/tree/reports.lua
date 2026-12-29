-- What a session that a chat asked for reports back to it (rex-tab --report, met in tabs.lua). Who asked for what is kept
-- here on the Mac: a report is typed into a chat, so no other machine may say which.
local names = require("tree.names")
local rows = require("tree.rows")

local M = {}

-- store.askers: { block of what was started = block of the chat that asked }. store.reports: { { to, text } } not typed yet.
function M.remember(store, started, asker)
  store.askers[started] = asker
end

-- A chat brought back has a new block.
function M.rename_block(store, old, new)
  store.askers[new], store.askers[old] = store.askers[old], nil
  for started, asker in pairs(store.askers) do
    if asker == old then store.askers[started] = new end
  end
  for _, report in ipairs(store.reports) do
    if report.to == old then report.to = new end
  end
end

local function is_chat(terminal)
  return rows.group(terminal) ~= "shell"
end

-- Typed into a shell a report would run as a command, and into a question it would answer that.
local function can_hear(terminal)
  return terminal.reachable and is_chat(terminal) and terminal.state ~= "blocked"
end

-- A control character could end the paste and press keys.
local function plain(text)
  return (text:gsub("[^%C\n\t]", ""))
end

-- Those the chat can't hear now wait, also while it has ended and can be brought back.
function M.pass(shared)
  local waiting, heard = {}, {}
  for _, report in ipairs(shared.store.reports) do
    local asker = shared.terminal_named(report.to)
    if asker and can_hear(asker) then heard[#heard + 1] = report
    elseif asker or shared.store.chats[report.to] then waiting[#waiting + 1] = report end
  end
  shared.store.reports = waiting
  for _, report in ipairs(heard) do
    names.ask(report.to, "input", { parts = { { paste = report.text }, { key = "enter" } } })
  end
end

-- Answers "sent", or why it was not.
function M.take(shared, terminal, text)
  local block = shared.store.askers[terminal.block]
  if not block then return "no chat asked for this session, so there is none to report to" end
  local asker = shared.terminal_named(block)
  if not asker or asker.reachable and not is_chat(asker) then return "the chat that asked for this session has ended" end
  table.insert(shared.store.reports, { to = block, text = plain("Report from " .. terminal.title .. ", which you asked for:\n" .. text) })
  M.pass(shared)
  return "sent"
end

-- One that ended and can be brought back may still report then.
function M.listen(store)
  rex.on("block_closed", function(_, event)
    if not store.chats[event.block_id] then store.askers[event.block_id] = nil end
  end)
end

return M
