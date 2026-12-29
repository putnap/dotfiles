-- What a right click on a row offers, as herdr's menus: { label, act() } each.
local rows = require("tree.rows")
local actions = require("tree.actions")
local chats = require("tree.chats")

local M = {}

-- "Move to …" every project but the one it is in.
local function moves(shared, project, move)
  local items = {}
  for _, name in ipairs(rows.projects(shared)) do
    if name ~= project then items[#items + 1] = { "Move to " .. name, function() move(name) end } end
  end
  return items
end

local function main_chat_item(shared, project, block)
  if project == rows.NO_PROJECT or shared.store.main[project] == block then return {} end
  return { { "Make main chat", function() shared.store.main[project] = block end } }
end

local function joined(...)
  local all = {}
  for _, items in ipairs({ ... }) do
    for _, item in ipairs(items) do all[#all + 1] = item end
  end
  return all
end

local function of_project(shared, window, row)
  return {
    { "New chat…", function() actions.new_chat(shared, window, row.project) end },
    { "Rename…", function() actions.ask_new_name(shared, window, row.project) end },
    { "Delete project", function() actions.delete_project(shared, row.project) end },
  }
end

local function of_chat(shared, window, row)
  local terminal = row.terminal
  local project, block = terminal.project, terminal.block
  local take_out = { "Take out of " .. project, function() actions.move(shared, terminal, rows.NO_PROJECT) end }
  return joined(
    { { shared.store.pins[block] and "Unpin" or "Pin", function() actions.pin_or_unpin(shared, block) end } },
    main_chat_item(shared, project, block),
    moves(shared, project, function(name) actions.move(shared, terminal, name) end),
    { { "New project from this chat…", function() actions.project_from(shared, window, terminal) end } },
    project ~= rows.NO_PROJECT and { take_out } or {},
    {
      { "Files", function() actions.open_or_close_files(shared, window, terminal) end },
      { "Changes", function() actions.open_or_close_review(shared, window, terminal) end },
    })
end

local function of_ended(shared, window, row)
  local chat = row.chat
  return joined(
    { { "Resume", function() actions.resume(shared, window, chat) end } },
    main_chat_item(shared, chat.project, chat.block),
    moves(shared, chat.project, function(name) chat.project = name end),
    { { "Remove from " .. chat.project, function() chats.forget(shared.store, chat.block) end } })
end

local OF = { project = of_project, chat = of_chat, card = of_chat, ended = of_ended, shell = of_chat }

function M.items(shared, window, row)
  return OF[row.kind] and OF[row.kind](shared, window, row) or {}
end

return M
