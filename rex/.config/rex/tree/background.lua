-- Programs that run on after a call returns, and what they answer. A plugin stands still while it waits for a program, and
-- Rex ends what a plugin started, but not a session of its own. The pipe closes once it is one.
local names = require("tree.names")

local M = {}

local ON_ITS_OWN = [[
  my ($seconds, $file) = splice(@ARGV, 0, 2);
  pipe(my $is_away, my $away);
  if (fork) { close $away; <$is_away>; exit }
  setsid();
  close $away;
  alarm $seconds;
  open STDOUT, '>', $file;
  exec @ARGV;
]]

-- It is ended after so many seconds, 0 for never. What it prints goes to the file.
function M.start(words, seconds, file)
  local command = { "/usr/bin/perl", "-MPOSIX=setsid", "-e", ON_ITS_OWN, tostring(seconds), file }
  for _, word in ipairs(words) do command[#command + 1] = word end
  rex.exec(command, { stdin = false, stdout = false, stderr = false })
end

local function quoted(word)
  local inside = word:gsub("'", "'\\''")
  return "'" .. inside .. "'"
end

-- A command as this computer runs it on a machine (server.lua's), through ssh when it is another.
function M.on(machine, words)
  if not machine.ssh then return words end
  local remote = {}
  for i, word in ipairs(words) do remote[i] = quoted(word) end
  return { "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5", machine.ssh, table.concat(remote, " ") }
end

-- A desktop notification.
function M.notify(title, text)
  M.start({
    "osascript", "-e", "on run {theTitle, theText}", "-e", "display notification theText with title theTitle", "-e", "end run", title, text,
  }, 10, "/dev/null")
end

-- The questions under way: { file, ends_at, on_answer } each.
function M.new()
  return {}
end

-- on_answer(text) is called with what it printed before its last line, "."; not when it prints none within so many seconds.
function M.ask(underway, words, seconds, on_answer)
  local file = os.tmpname()
  M.start(words, seconds, file)
  underway[#underway + 1] = { file = file, ends_at = rex.time.now() + seconds, on_answer = on_answer }
end

local function answer_in(text)
  if text == ".\n" then return "" end
  return text:match("^(.*\n)%.\n$")
end

-- Answers whether there was one.
function M.take_answers(underway)
  local took = false
  for i = #underway, 1, -1 do
    local asked = underway[i]
    local answer = answer_in(names.text_of(asked.file))
    if answer or rex.time.now() > asked.ends_at then
      table.remove(underway, i)
      os.remove(asked.file)
    end
    if answer then
      asked.on_answer(answer)
      took = true
    end
  end
  return took
end

return M
