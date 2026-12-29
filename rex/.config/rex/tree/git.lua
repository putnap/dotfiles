-- Each terminal's git checkout and its pull request, asked on the machine it runs on. The answers are kept, so
-- drawing never waits; a machine that doesn't answer keeps its last ones.
local names = require("tree.names")
local background = require("tree.background")

local M = {}

local PULL_REQUEST = { "state", "checks", "url", "issue", "number", "title" }
-- made: those a chat made, by their address, asked on this computer.
local ASKS = {
  checkouts = { seconds = 30, fields = { "repository", "main", "branch", "changed", "top", "added", "removed" } },
  pull_requests = { seconds = 180, fields = PULL_REQUEST },
  made = { seconds = 180, fields = PULL_REQUEST },
}
local GIVE_UP_AFTER = 60

local SCRIPT = names.text_of(names.FOLDER .. "/git.sh")

-- checkouts, pull_requests, made: { ["machine:folder"] = the fields of ASKS }, a pull request's address for a folder in made.
-- asked: { ["ask:machine"] = { at, about } }. underway: background.lua's.
function M.new()
  return { checkouts = {}, pull_requests = {}, made = {}, asked = {}, underway = background.new() }
end

local function key(machine, folder)
  return machine .. ":" .. folder
end

-- terminal: anything with a machine and a folder.
function M.of(git, terminal)
  local at = key(terminal.machine, terminal.folder)
  return git.checkouts[at], git.pull_requests[at]
end

-- A linked one, which can be deleted. A submodule's .git folder is inside its parent's.
function M.is_worktree(checkout)
  return checkout ~= nil and checkout.top ~= checkout.main and not checkout.main:find("/.git/", 1, true)
end

function M.made_at(git, url)
  return git.made[key("local", url)]
end

local WORKSPACE = "^https://linear%.app/([%w-]+)/"

-- The Linear issue its pull request names, else the one its branch does, in the workspace any other names.
function M.issue_of(git, terminal)
  local checkout, pull_request = M.of(git, terminal)
  if pull_request and pull_request.issue ~= "" then return pull_request.issue end
  local ticket = checkout and checkout.branch:match("%a+%-%d+")
  for _, other in pairs(git.pull_requests) do
    local workspace = other.issue:match(WORKSPACE)
    if ticket and workspace then return "https://linear.app/" .. workspace .. "/issue/" .. ticket:upper() end
  end
  return nil
end

local function add_once(list, seen, item)
  if item == "" or seen[item] then return end
  seen[item] = true
  list[#list + 1] = item
end

local function folders_on(machine, places)
  local folders, seen = {}, {}
  for _, place in ipairs(places) do
    if place.machine == machine.label and place.reachable then add_once(folders, seen, place.folder) end
  end
  table.sort(folders)
  return folders
end

local function answers_in(text, fields)
  local answers = {}
  for line in text:gmatch("[^\n]+") do
    local values = {}
    for value in (line .. "\t"):gmatch("([^\t]*)\t") do values[#values + 1] = value end
    if #values > 1 then
      local answer = {}
      for i, field in ipairs(fields) do answer[field] = values[i + 1] or "" end
      answers[values[1]] = answer
    end
  end
  return answers
end

-- One that has no answer any more has none.
local function keep(git, ask, machine, about, text)
  local answers = answers_in(text, ASKS[ask].fields)
  for _, item in ipairs(about) do git[ask][key(machine, item)] = answers[item] end
end

-- Asks what is due: every so many seconds, or at once when there is something new to ask about.
local function ask_if_due(git, ask, machine, about)
  local last, listed = git.asked[key(ask, machine.label)], table.concat(about, "\n")
  local same = last and last.about == listed
  if #about == 0 or same and rex.time.now() - last.at < ASKS[ask].seconds then return end
  git.asked[key(ask, machine.label)] = { at = rex.time.now(), about = listed }
  local words = { "sh", "-c", SCRIPT, "sh", ask }
  for _, item in ipairs(about) do words[#words + 1] = item end
  background.ask(git.underway, background.on(machine, words), GIVE_UP_AFTER, function(text) keep(git, ask, machine.label, about, text) end)
end

-- Now, not when it is due: a pull request may be newer than the last answer. on_told() follows this one.
function M.ask_pull_request(git, machine, folder, on_told)
  local words = { "sh", "-c", SCRIPT, "sh", "pull_requests", folder }
  background.ask(git.underway, background.on(machine, words), GIVE_UP_AFTER, function(text)
    keep(git, "pull_requests", machine.label, { folder }, text)
    on_told()
  end)
end

-- places: { machine, folder, reachable } each. made: the addresses of pull requests.
function M.ask(git, places, made, machines)
  for _, machine in ipairs(machines) do
    local folders = folders_on(machine, places)
    ask_if_due(git, "checkouts", machine, folders)
    ask_if_due(git, "pull_requests", machine, folders)
  end
  ask_if_due(git, "made", { label = "local" }, made)
end

-- Answers whether there was one.
function M.take_answers(git)
  return background.take_answers(git.underway)
end

return M
