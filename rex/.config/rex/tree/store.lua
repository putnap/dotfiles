-- What the tree remembers across restarts, in one file on this Mac.
local names = require("tree.names")
local windows = require("tree.windows")

local M = {}

M.FOLDER = (os.getenv("XDG_STATE_HOME") or os.getenv("HOME") .. "/.local/state") .. "/rex-tree"
local FILE = M.FOLDER .. "/state.json"

-- projects: their names, as listed (rows.lua). pins: { block = true }. main: { project = its main chat's block }. chats: { block = a chat of a project } (chats.lua).
-- width, tab_columns: the tree's and a tab's, in columns (windows.lua). panel_hidden: whether you put the project panel away. ready: { block = a chat that stopped working } (ready.lua).
-- askers, reports: which chat asked for a session, and what is yet to be told to it (reports.lua).
function M.load()
  local text = names.text_of(FILE)
  local kept = text ~= "" and rex.json.decode(text) or {}
  local store = { saved = text, width = kept.width or windows.WIDE, tab_columns = kept.tab_columns, panel_hidden = kept.panel_hidden == true }
  for _, part in ipairs({ "projects", "pins", "main", "chats", "ready", "askers", "reports" }) do store[part] = kept[part] or {} end
  return store
end

function M.save(store)
  local text = rex.json.encode({ projects = store.projects, pins = store.pins, main = store.main, width = store.width, tab_columns = store.tab_columns, panel_hidden = store.panel_hidden, chats = store.chats, ready = store.ready, askers = store.askers, reports = store.reports })
  if text == store.saved then return end
  if store.saved == "" then rex.exec({ "mkdir", "-p", M.FOLDER }) end
  if M.write(FILE, text) then store.saved = text end
end

-- Whole or not at all, for whoever reads it meanwhile. Answers whether it could.
function M.write(path, text)
  local file, problem = io.open(path .. ".part", "w")
  if not file then rex.log("warn", "tree: could not save: " .. problem) return false end
  file:write(text)
  file:close()
  os.rename(path .. ".part", path)
  return true
end

return M
