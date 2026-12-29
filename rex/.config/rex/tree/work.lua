-- What the chats work on, wherever they do: Claude started in one checkout often works in a worktree it made, or hands the
-- work to subagents that do, and moves on to another branch. So beside each chat's own folder there are those its
-- transcript names (said.lua), and the pull requests it made. A chat is a running terminal, or a kept one that ended.
local git = require("tree.git")
local said = require("tree.said")
local chats = require("tree.chats")
local rows = require("tree.rows")

local M = {}

function M.about(shared, chat)
  return said.about(shared.said, chats.session_of(chat))
end

function M.is_empty(shared, chat)
  return said.is_empty(shared.said, chats.session_of(chat))
end

-- What brings a chat back, in the permission mode it last ran in; nil for a terminal without one.
function M.command_of(shared, chat)
  local brings_back, mode = chat.resume or chat.command, M.about(shared, chat).mode
  if not brings_back or mode == "" then return brings_back end
  local command = { table.unpack(brings_back) }
  table.move({ "--permission-mode", mode }, 1, 2, #command + 1, command)
  return command
end

local NAMELESS = { ["Claude Code"] = true, ["claude"] = true }

-- A chat Claude has not named yet goes by what it was first asked.
function M.name_chats(shared, terminals)
  for _, terminal in ipairs(terminals) do
    local asked = M.about(shared, terminal).asked
    if NAMELESS[terminal.title] and asked ~= "" then terminal.title = asked end
  end
end

local function all_chats(shared, terminals)
  local all = {}
  for _, list in ipairs({ terminals, shared.ended }) do
    for _, chat in ipairs(list) do
      if chats.session_of(chat) then all[#all + 1] = chat end
    end
  end
  return all
end

local function ask_what_was_said(shared, all)
  local asked = {}
  for _, chat in ipairs(all) do
    if chat.reachable ~= false then asked[#asked + 1] = { machine = chat.machine, session = chats.session_of(chat), state = chat.state, ended = chat.reachable == nil } end
  end
  said.ask(shared.said, asked, shared.machines)
end

-- Asks, for all of them, what is due. The answers come later (take_answers).
function M.ask(shared, terminals)
  local all, places, made = all_chats(shared, terminals), {}, {}
  ask_what_was_said(shared, all)
  for _, terminal in ipairs(terminals) do places[#places + 1] = terminal end
  for _, chat in ipairs(all) do
    for _, folder in ipairs(M.about(shared, chat).folders) do
      places[#places + 1] = { machine = chat.machine, folder = folder, reachable = chat.reachable ~= false }
    end
    for _, url in ipairs(M.about(shared, chat).urls) do made[#made + 1] = url end
  end
  git.ask(shared.git, places, made, shared.machines)
end

-- One that ended before its first message has nothing to come back to. The main chat stays, as its project's heading.
local function forget_empty(shared)
  for _, chat in ipairs(shared.ended) do
    if M.is_empty(shared, chat) and shared.store.main[chat.project] ~= chat.block then chats.forget(shared.store, chat.block) end
  end
end

function M.take_answers(shared)
  local was_said, of_git = said.take_answers(shared.said), git.take_answers(shared.git)
  if was_said then forget_empty(shared) end
  return was_said or of_git
end

-- Where a chat is itself: { chat, machine, folder, checkout, pull_request }.
function M.place(shared, chat)
  local checkout, pull_request = git.of(shared.git, chat)
  return { chat = chat, machine = chat.machine, folder = chat.folder, checkout = checkout, pull_request = pull_request }
end

-- The worktrees it works in besides, each such a place.
function M.worktrees(shared, chat)
  local found, seen = {}, {}
  for _, folder in ipairs(M.about(shared, chat).folders) do
    local checkout, pull_request = git.of(shared.git, { machine = chat.machine, folder = folder })
    if checkout and checkout.top ~= checkout.main and not seen[checkout.top] then
      seen[checkout.top] = true
      found[#found + 1] = { chat = chat, machine = chat.machine, folder = checkout.top, checkout = checkout, pull_request = pull_request }
    end
  end
  return found
end

-- The pull requests a chat made, wherever it works now.
function M.made(shared, chat)
  local found = {}
  for _, url in ipairs(M.about(shared, chat).urls) do found[#found + 1] = git.made_at(shared.git, url) end
  return found
end

-- A project's chats, those that ended too.
function M.chats_of(shared, project)
  local found = {}
  for _, chat in ipairs(all_chats(shared, shared.terminals)) do
    if chat.project == project then found[#found + 1] = chat end
  end
  return found
end

-- { ["#number title"] = true } of every pull request of the projects' chats.
function M.claimed(shared)
  local claimed = {}
  local function claim(pull_request)
    if pull_request then claimed["#" .. pull_request.number .. " " .. pull_request.title] = true end
  end
  for _, chat in ipairs(all_chats(shared, shared.terminals)) do
    if chat.project ~= rows.NO_PROJECT then
      claim(select(2, git.of(shared.git, chat)))
      for _, worktree in ipairs(M.worktrees(shared, chat)) do claim(worktree.pull_request) end
      for _, pull_request in ipairs(M.made(shared, chat)) do claim(pull_request) end
    end
  end
  return claimed
end

return M
