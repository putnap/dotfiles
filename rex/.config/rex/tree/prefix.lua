-- The keys after ctrl+\ in a popup, as herdr-app shows them (mods/keys): every group at once, and the next key does what it
-- does. What there is to press is keys.lua's; prefix/main.js draws it.
local names = require("tree.names")
local popup = require("tree.popup")
local background = require("tree.background")
local keys = require("keys")

local M = {}

-- In cells, and no more than this share of the tab.
local COLUMNS, LINES, MOST = 134, 24, 0.95
-- In seconds. An action may take 30, and all_keys waits for you to pick.
local DONE_WITHIN = 600
local WITH_SHIFT = { ["4"] = "$", ["7"] = "&", [","] = "<", ["/"] = "?", ["["] = "{", ["]"] = "}", ["\\"] = "|" }

-- "shift+c" is C and "ctrl+g" ctrl-g, as a terminal tells them and herdr shows them.
local function as_typed(key)
  local shifted = key:match("^shift%+(.)$")
  if shifted then return WITH_SHIFT[shifted] or shifted:upper() end
  return (key:gsub("%+", "-"))
end

local function groups_to_show()
  local groups, by_typed = {}, {}
  for i, group in ipairs(keys.AFTER_PREFIX) do
    groups[i] = { name = group.name, keys = {} }
    for j, key in ipairs(group.keys) do
      groups[i].keys[j] = { key = as_typed(key[1]), says = key.says }
      by_typed[as_typed(key[1])] = key
    end
  end
  return groups, by_typed
end

local function in_the_middle(shared, size)
  local width = math.min(MOST, COLUMNS / (shared.widths.tab_columns or COLUMNS))
  local height = math.min(MOST, LINES / (size.rows or LINES))
  return { (1 - width) / 2, (1 - height) / 2, width, height }
end

-- Says what went wrong and nothing else, ended with background.lua's ".".
local DO = [["$@" 2>&1 >/dev/null; echo .]]

-- As if its key was pressed in the app: an action of init.lua's asks the app it came from in turn. Its own key leads from
-- the popup on to the list of all keys, as in herdr.
local function press(shared, key, rex_command, app, terminal)
  local action = key[2] == "prefix_keys" and "all_keys" or key[2]
  local words = { "/bin/sh", "-c", DO, "sh", rex_command, "-C", app, "do", action, "-s", terminal.session, "-b", terminal.block }
  if key[3] then table.insert(words, "--args") table.insert(words, rex.json.encode(key[3])) end
  background.ask(shared.underway, words, DONE_WITHIN, function(problem)
    if problem ~= "" then background.notify("ctrl+\\ " .. as_typed(key[1]) .. " failed", problem) end
  end)
end

function M.open(shared, window, terminal)
  local groups, by_typed = groups_to_show()
  -- The app that shows a tree owns it.
  local size = names.ask(window.sidebar, "size")
  popup.ask(shared.popup, window, { "keys", rex.json.encode(groups), script = "../prefix/start.sh", bounds = in_the_middle(shared, size) }, function(answer)
    local chosen = rex.json.decode(answer)
    press(shared, by_typed[chosen.key], chosen.rex, size.owner, terminal)
  end)
end

return M
