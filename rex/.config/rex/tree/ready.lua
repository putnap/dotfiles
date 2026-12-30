-- "Ready for review", kept until you are through with a chat, as herdr's. Rex's own "done" goes the moment you look;
-- here a chat that stopped working stays ready until you looked at it a few seconds and went on to another, it works
-- again, its pull request lands or closes meanwhile, or you click its check.
local M = {}

-- A shorter look was passing through.
local REVIEWED_AFTER = 3
local FINISHED = { merged = true, closed = true }

-- arrived: { block = when you went to it }. working: { block = true } at the last read.
function M.new()
  return { arrived = {}, working = {} }
end

local function next_entry(entry, terminal, was_working, pull_request)
  if terminal.state == "working" then return nil end
  if was_working or not entry then
    return { ready = was_working or terminal.state == "done", pull_request = pull_request }
  end
  if FINISHED[pull_request] and not FINISHED[entry.pull_request] then entry.ready = false end
  return entry
end

-- Sets each chat's state to done or idle by what is kept in ready.
function M.mark(ready, terminals)
  for _, terminal in ipairs(terminals) do
    local kept, state = ready[terminal.block], terminal.state
    if kept and (state == "done" or state == "idle") then terminal.state = kept.ready and "done" or "idle" end
  end
end

-- Answers what is kept from now on, each chat marked by it. pull_request_of(terminal): its state, or "".
function M.follow(looks, ready, terminals, pull_request_of)
  local kept, working = {}, {}
  for _, terminal in ipairs(terminals) do
    local block, state = terminal.block, terminal.state
    if state == "working" then working[block] = true end
    if not terminal.reachable then
      kept[block] = ready[block]
    elseif state == "working" or state == "done" or state == "idle" then
      kept[block] = next_entry(ready[block], terminal, looks.working[block], pull_request_of(terminal))
    end
  end
  M.mark(kept, terminals)
  looks.working = working
  return kept
end

function M.dismiss(ready, block)
  if ready[block] then ready[block].ready = false end
end

function M.go(looks, ready, from, to)
  if from and from ~= to and rex.time.now() - (looks.arrived[from] or 0) >= REVIEWED_AFTER then M.dismiss(ready, from) end
  looks.arrived[to] = rex.time.now()
end

return M
