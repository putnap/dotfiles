-- What each chat was first asked and last said, where it worked and the pull requests it made, off its transcript, which is on
-- the machine it runs on.
local names = require("tree.names")
local background = require("tree.background")

local M = {}

local SCRIPT = names.text_of(names.FOLDER .. "/said.sh")
local SECONDS, GIVE_UP_AFTER = 60, 50
local LONGEST = 280

-- of: { [session] = { asked, said, folders = {}, urls = {}, mode } }. empty: { [session] = true } of those that ended without a
-- transcript. asked: { [machine] = { at, about } }. underway:
-- background.lua's.
function M.new()
  return { of = {}, empty = {}, asked = {}, underway = background.new() }
end

-- One plain line: markdown's marks and line breaks go, and a long text is cut.
local function shortened(text)
  local plain = text:gsub("[*`#>]", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  return rex.text.truncate(plain, LONGEST, "…")
end

local function first_asked(line)
  local entry = line ~= "" and rex.json.decode(line) or {}
  return shortened(entry.lastPrompt or "")
end

-- The question it waits on, else the text of its last reply.
local function last_said(line)
  local message = line ~= "" and (rex.json.decode(line) or {}).message or {}
  local texts = {}
  for _, part in ipairs(message.content or {}) do
    local questions = part.name == "AskUserQuestion" and part.input and part.input.questions
    if questions and questions[1] then return shortened(questions[1].question or "") end
    if part.type == "text" then texts[#texts + 1] = part.text end
  end
  return shortened(table.concat(texts, "\n"))
end

local function words_in(text)
  local words = {}
  for word in text:gmatch("%S+") do words[#words + 1] = word end
  return words
end

-- ended: { [session] = true } of those that had when this was asked: one that runs may only just write its first message.
local function keep(said, text, ended)
  for line in text:gmatch("[^\n]+") do
    local session, first, last, folders, urls, mode = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
    if session then said.of[session] = { asked = first_asked(first), said = last_said(last), folders = words_in(folders), urls = words_in(urls), mode = mode } end
    if ended[line] then said.empty[line] = true end
  end
end

-- chats: { machine, session, state, ended } each. Asked each minute, and when one of them starts, stops or waits.
function M.ask(said, chats, machines)
  for _, machine in ipairs(machines) do
    local words, about, ended = { "sh", "-c", SCRIPT, "sh" }, {}, {}
    for _, chat in ipairs(chats) do
      if chat.machine == machine.label then
        words[#words + 1] = chat.session
        about[#about + 1] = chat.session .. (chat.state or "")
        if chat.ended then ended[chat.session] = true end
      end
    end
    local last, listed = said.asked[machine.label], table.concat(about, " ")
    if #about > 0 and not (last and last.about == listed and rex.time.now() - last.at < SECONDS) then
      said.asked[machine.label] = { at = rex.time.now(), about = listed }
      background.ask(said.underway, background.on(machine, words), GIVE_UP_AFTER, function(text) keep(said, text, ended) end)
    end
  end
end

function M.take_answers(said)
  return background.take_answers(said.underway)
end

local NOTHING = { asked = "", said = "", folders = {}, urls = {}, mode = "" }

function M.is_empty(said, session)
  return session ~= nil and said.empty[session] == true
end

function M.about(said, session)
  return session and said.of[session] or NOTHING
end

return M
