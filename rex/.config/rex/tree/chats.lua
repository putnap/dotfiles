-- The projects' chats, kept once they end so that a click brings them back, as herdr's. A chat goes by its terminal's
-- block; brought back it has a new one, and what was known of the old goes along.
local rows = require("tree.rows")
local reports = require("tree.reports")

local M = {}

local function session_in(command)
  for i, word in ipairs(command) do
    if word == "--resume" then return command[i + 1] end
  end
  return nil
end

-- The Claude session of a terminal's chat, or of one kept; nil for any other terminal.
function M.session_of(chat)
  return session_in(chat.resume or chat.command or {})
end

local function chat_of(terminal)
  return {
    block = terminal.block, project = terminal.project, title = terminal.title, machine = terminal.machine,
    folder = (terminal.folder:gsub(" %(deleted%)$", "")), command = terminal.resume,
  }
end

function M.rename_block(store, old, new)
  store.pins[new], store.pins[old] = store.pins[old], nil
  for project, block in pairs(store.main) do
    if block == old then store.main[project] = new end
  end
  store.chats[old] = nil
  reports.rename_block(store, old, new)
end

-- Another block's chat with the same session is this one, before it was brought back.
local function take_over(store, chat)
  local session = M.session_of(chat)
  for block, other in pairs(store.chats) do
    if block ~= chat.block and session and M.session_of(other) == session then M.rename_block(store, block, chat.block) end
  end
end

-- Answers { block = true } of the chats that run, or whose machine doesn't answer.
function M.follow(store, terminals)
  local running = {}
  for _, terminal in ipairs(terminals) do
    if terminal.resume and rows.group(terminal) ~= "shell" then
      local chat = chat_of(terminal)
      take_over(store, chat)
      store.chats[terminal.block], running[terminal.block] = chat, true
    elseif not terminal.reachable then
      running[terminal.block] = true
    end
  end
  for block, chat in pairs(store.chats) do
    if not running[block] and chat.project == rows.NO_PROJECT then M.forget(store, block) end
  end
  return running
end

function M.forget(store, block)
  store.chats[block], store.pins[block] = nil, nil
  for project, main in pairs(store.main) do
    if main == block then store.main[project] = nil end
  end
end

-- Those that ended, by their title.
function M.ended(store, running)
  local ended = {}
  for block, chat in pairs(store.chats) do
    if not running[block] then ended[#ended + 1] = chat end
  end
  table.sort(ended, function(a, b) return a.title .. a.block < b.title .. b.block end)
  return ended
end

-- It keeps its place, unless it becomes part of another.
local function rename_in(projects, old, new)
  local names, has_new = {}, false
  for _, name in ipairs(projects) do has_new = has_new or name == new end
  for _, name in ipairs(projects) do
    if name ~= old then names[#names + 1] = name elseif not has_new then names[#names + 1] = new end
  end
  return names
end

function M.rename_project(store, old, new)
  store.projects = rename_in(store.projects, old, new)
  store.main[new], store.main[old] = store.main[old], nil
  for _, chat in pairs(store.chats) do
    if chat.project == old then chat.project = new end
  end
end

return M
