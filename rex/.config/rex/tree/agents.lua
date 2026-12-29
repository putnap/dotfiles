-- Which programs are agents and how they are doing, also when they have not said so themselves.
-- From rex-agents (https://github.com/irfn/rex-agents, MIT, scan.lua and bin/rex-agents).
local M = {}

local PROGRAMS = { claude = true, codex = true, opencode = true, pi = true }
local WAITS_FOR = { permission = "needs approval", question = "has a question", auth = "needs a login" }

-- process: as Rex describes one.
function M.is_agent(process)
  for _, name in ipairs({ process.argv0 or "", process.name or "", process.invoked_path or "" }) do
    if PROGRAMS[name:match("([^/]+)$")] then return true end
  end
  return false
end

-- Claude puts ✳ in front of its title when idle, and a spinner while it works.
local function state_in(title)
  local mark = title:match("^(%S+) ")
  if not mark or mark:find("[%w%p]") or mark == "✳" then return "idle" end
  return "working"
end

-- Rex drops a "done" once it has been seen, and the agent says nothing more until its next turn.
function M.state(reported, running, title)
  if reported then return reported end
  if M.is_agent(running) then return state_in(title) end
  return nil
end

function M.reason(kind, message)
  local reason = WAITS_FOR[kind] or "needs input"
  if message and message ~= "" then return reason .. ": " .. message end
  return reason
end

return M
