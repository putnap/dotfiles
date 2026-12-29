-- What the foot of the tree tells (foot.lua), as herdr's shelves: pull requests to review, how much of the Claude accounts
-- is spent, and what stopped working. Each is asked every so often (shelves.sh); what is new in an answer is also a
-- notification.
local names = require("tree.names")
local background = require("tree.background")

local M = {}

M.PROXY_PAGE = "http://papulab.tail0d6b22.ts.net/management.html"

local SCRIPT = names.FOLDER .. "/shelves.sh"

-- What each asks about, and the fields of the lines it answers with. every: seconds.
local ASKS = {
  reviews = { every = 180, fields = { "list", "number", "title", "url", "failing", "approved" } },
  accounts = { every = 180, fields = { "name", "in_use", "trouble", "five_hours", "five_hours_reset", "week", "week_reset", "fable", "fable_reset" } },
  -- They also copy what a machine lacks, over ssh.
  gcloud = { every = 300, of_machines = true, fields = { "said" } },
  sync = { every = 300, of_machines = true, fields = { "machine", "kind", "problem" } },
  pages = { every = 60, of_machines = true, fields = { "page" } },
}
local GIVE_UP_AFTER, SIGN_IN_WITHIN = 240, 600

-- told: { [an ask] = its last answer, a table for each line; nil before the first }. next_at: { [an ask] = when }.
-- all_accounts: whether each account is asked, not only the one in use. usage: { [account] = its last line with numbers }.
-- waits: seconds between two asks of the accounts. signing_in_until: when the browser is no longer waited for.
function M.new()
  return { told = {}, next_at = {}, all_accounts = false, usage = {}, waits = ASKS.accounts.every, signing_in_until = 0, underway = background.new() }
end

local function lines_in(text, fields)
  local lines = {}
  for line in text:gmatch("[^\n]+") do
    local values, entry = {}, {}
    for value in (line .. "\t"):gmatch("([^\t]*)\t") do values[#values + 1] = value end
    for i, field in ipairs(fields) do entry[field] = values[i] or "" end
    lines[#lines + 1] = entry
  end
  return lines
end

-- The first line of gcloud's answer is one of these, the rest are machines.
local LOGIN_STATES = { ["signed-in"] = true, ["signed-out"] = true, offline = true }

-- What a line is worth a notification for: { title, text, id = what makes it the same news as before } each.
local NEWS = {
  reviews = function(line)
    local news, text = {}, "#" .. line.number .. " " .. line.title
    if line.list == "waiting" then news[1] = { "Review requested", text }
    else
      if line.failing ~= "" then news[#news + 1] = { "Checks failing", text } end
      if line.approved ~= "" then news[#news + 1] = { "Approved", text } end
    end
    return news
  end,
  gcloud = function(line)
    if line.said == "signed-out" then return { { "Google Cloud sign-in ran out", "A click at the foot of the tree signs in again." } } end
    if LOGIN_STATES[line.said] then return {} end
    return { { "gcloud login not copied", line.said .. " doesn't have this Mac's gcloud login." } }
  end,
  sync = function(line)
    if line.kind == "restored" then return { { "Atuin key restored", line.machine .. " " .. line.problem } } end
    return { { "Atuin sync is broken", line.machine .. ": " .. line.problem, id = line.machine .. line.kind } }
  end,
  pages = function(line) return { { "New page", line.page } } end,
  accounts = function() return {} end,
}

local function news_in(ask, lines)
  local all = {}
  for _, line in ipairs(lines) do
    for _, news in ipairs(NEWS[ask](line)) do all[#all + 1] = news end
  end
  return all
end

local function id_of(news)
  return news[1] .. (news.id or news[2])
end

-- What is wrong with atuin's sync, without the keys that were put back.
function M.sync_problems(lines)
  local problems = {}
  for _, line in ipairs(lines or {}) do
    if line.kind ~= "restored" then problems[#problems + 1] = line end
  end
  return problems
end

local function login_in(lines)
  return lines[1] and lines[1].said
end

local function announce_recovery(ask, before, lines)
  if ask == "gcloud" and login_in(before) == "signed-out" and login_in(lines) == "signed-in" then
    background.notify("Google Cloud is signed in again", "Every machine gets the login too.")
  elseif ask == "sync" and #M.sync_problems(before) > 0 and #M.sync_problems(lines) == 0 then
    background.notify("Atuin sync works again", "Every machine's sessions reach this Mac.")
  end
end

-- The first answer after a start is no news.
local function announce(ask, before, lines)
  if not before then return end
  local known = {}
  for _, news in ipairs(news_in(ask, before)) do known[id_of(news)] = true end
  for _, news in ipairs(news_in(ask, lines)) do
    if not known[id_of(news)] then background.notify(news[1], news[2]) end
  end
  announce_recovery(ask, before, lines)
end

local MOST_BETWEEN = 30 * 60

-- An account whose usage could not be read shows what it last was. Anthropic throttles that question, so each time it
-- fails it is asked half as often.
local function keep_usage(shelves, lines)
  local failed = false
  for i, line in ipairs(lines) do
    if line.week ~= "" or line.five_hours ~= "" then shelves.usage[line.name] = line
    else
      failed = true
      local last = shelves.usage[line.name] or line
      lines[i] = setmetatable({ in_use = line.in_use, trouble = line.trouble, stale = true }, { __index = last })
    end
  end
  shelves.waits = failed and math.min(shelves.waits * 2, MOST_BETWEEN) or ASKS.accounts.every
end

local function keep(shelves, ask, text)
  local lines = lines_in(text, ASKS[ask].fields)
  if ask == "accounts" then
    keep_usage(shelves, lines)
    shelves.next_at.accounts = rex.time.now() + shelves.waits
  end
  announce(ask, shelves.told[ask], lines)
  shelves.told[ask] = lines
end

local function command(...)
  return { "/bin/bash", SCRIPT, ... }
end

local function words_for(shelves, ask, machines)
  if ask == "accounts" then return command(ask, shelves.all_accounts and "all" or "in_use") end
  local words = command(ask)
  for _, machine in ipairs(ASKS[ask].of_machines and machines or {}) do words[#words + 1] = machine.ssh end
  return words
end

-- Asks what is due. The answers come later (take_answers).
function M.ask(shelves, machines)
  local now = rex.time.now()
  for ask, about in pairs(ASKS) do
    if now >= (shelves.next_at[ask] or 0) then
      shelves.next_at[ask] = now + about.every
      background.ask(shelves.underway, words_for(shelves, ask, machines), GIVE_UP_AFTER, function(text) keep(shelves, ask, text) end)
    end
  end
end

function M.take_answers(shelves)
  return background.take_answers(shelves.underway)
end

-- Folded, only the account in use is asked, and shown.
function M.show_accounts(shelves, all)
  shelves.all_accounts, shelves.next_at.accounts = all, 0
end

function M.is_signing_in(shelves)
  return rex.time.now() < shelves.signing_in_until
end

-- Once at a time. Then gcloud is asked again, which copies the new login on.
function M.sign_in(shelves)
  if M.is_signing_in(shelves) then return end
  shelves.signing_in_until = rex.time.now() + SIGN_IN_WITHIN
  background.ask(shelves.underway, command("sign_in"), SIGN_IN_WITHIN, function()
    shelves.signing_in_until, shelves.next_at.gcloud = 0, 0
  end)
end

return M
