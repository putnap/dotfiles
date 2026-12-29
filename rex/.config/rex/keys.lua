-- Every key, from herdr-app's keys.json and the ones after its ctrl+\, ~/.config/tmux/tmux.conf and ~/.config/ghostty/config.
-- Those Rex has itself are left out: cmd+1 to 9, cmd+shift+p, cmd+f, cmd+alt and an arrow. With shift it has those too, but
-- they know nothing of the tree.
local M = {}

local KEYS = {
  { "cmd+p", "search" },
  { "cmd+n", "new_chat" },
  { "cmd+shift+n", "new_shell" },
  { "cmd+t", "new_tab" },
  { "cmd+w", "close_tab" },
  { "cmd+b", "tree_toggle" },
  { "ctrl+shift+d", "tree_toggle" },
  { "cmd+.", "show_or_hide_panel" },
  { "cmd+e", "tree_next_waiting" },
  { "cmd+/", "all_keys" },
  { "cmd+shift+/", "all_keys" },
  { "ctrl+shift+/", "all_keys" },
  { "f2", "client.tab.rename" },
  { "shift+f2", "rename_project" },
  { "shift+down", "tree_step", { by = 1 } },
  { "shift+up", "tree_step", { by = -1 } },
  { "cmd+]", "tree_step", { by = 1 } },
  { "cmd+[", "tree_step", { by = -1 } },
  { "cmd+alt+]", "tree_step_project", { by = 1 } },
  { "cmd+alt+[", "tree_step_project", { by = -1 } },
  { "ctrl+shift+j", "tree_step_inbox", { by = 1 } },
  { "ctrl+shift+k", "tree_step_inbox", { by = -1 } },
  { "ctrl+shift+i", "tree_latest_waiting" },
  { "shift+left", "client.tab.previous" },
  { "shift+right", "client.tab.next" },
  { "ctrl+shift+\\", "pane.split", { direction = "right" } },
  { "ctrl+shift+-", "pane.split", { direction = "down" } },
  { "ctrl+shift+c", "claude_beside" },
  { "ctrl+shift+=", "pane.move_to_new_tab" },
  { "ctrl+shift+w", "pane.close" },
  { "cmd+alt+shift+left", "swap_pane", { direction = "left" } },
  { "cmd+alt+shift+right", "swap_pane", { direction = "right" } },
  { "cmd+alt+shift+up", "swap_pane", { direction = "up" } },
  { "cmd+alt+shift+down", "swap_pane", { direction = "down" } },
  { "ctrl+v", "pane.paste" },
  { "cmd+l", "issues" },
  { "ctrl+shift+l", "issue_beside" },
}

-- Keys Rex has itself, for the hints of the tree's buttons.
local REX_KEYS = { { "cmd+shift+p", "client.palette.toggle" }, { "cmd+,", "client.settings" } }

local PREFIX = "ctrl+\\>"
local AFTER_PREFIX = {
  { "ctrl+\\", "pane.send_key", { key = "ctrl+\\" } },
  -- Tabs
  { "c", "new_tab" },
  { "shift+c", "claude_in_tab" },
  { "n", "client.tab.next" },
  { "p", "client.tab.previous" },
  { ",", "client.tab.rename" },
  { "shift+t", "client.tab.rename" },
  { "shift+7", "client.tab.close" },
  { "shift+x", "client.tab.close" },
  -- Projects
  { "s", "search" },
  { "shift+s", "past_sessions" },
  { "w", "search" },
  { "ctrl+o", "search" },
  { "shift+n", "new_project" },
  { "shift+4", "rename_project" },
  { "shift+w", "rename_project" },
  { "shift+d", "close_session" },
  -- Panes
  { "v", "pane.split", { direction = "right" } },
  { "\\", "pane.split", { direction = "right" } },
  { "shift+\\", "pane.split", { direction = "right" } },
  { "-", "pane.split", { direction = "down" } },
  { "j", "pane.focus", { direction = "down" } },
  { "k", "pane.focus", { direction = "up" } },
  { "l", "pane.focus", { direction = "right" } },
  { "o", "next_pane" },
  { "tab", "next_pane" },
  { ";", "client.navigate.back" },
  { "shift+k", "swap_pane", { direction = "up" } },
  { "shift+j", "swap_pane", { direction = "down" } },
  { "shift+[", "swap_pane", { direction = "left" } },
  { "shift+]", "swap_pane", { direction = "right" } },
  { "z", "pane.zoom" },
  { "x", "close_pane" },
  -- The chat
  { "space", "menu" },
  { "m", "pin" },
  { "f", "fork_beside" },
  { "shift+f", "fork_in_tab" },
  { "shift+,", "rename_chat" },
  { "t", "chat_terminal" },
  { "r", "review" },
  { "shift+r", "answer_notes" },
  -- Git and links
  { "g", "lazygit" },
  { "ctrl+g", "pick_worktree" },
  { "ctrl+x", "remove_worktree" },
  { "h", "github_dashboard" },
  { "i", "pull_request" },
  { "shift+i", "issue" },
  { "a", "artifacts" },
  -- The app
  { "ctrl+s", "client.settings" },
  { "ctrl+r", "client.config.reload" },
  { "/", "all_keys" },
  { "shift+/", "all_keys" },
}
for n = 1, 9 do
  AFTER_PREFIX[#AFTER_PREFIX + 1] = { tostring(n), "client.tab.goto", { index = n } }
  KEYS[#KEYS + 1] = { "ctrl+" .. n, "tree_project", { by = n } }
end
for _, key in ipairs(AFTER_PREFIX) do KEYS[#KEYS + 1] = { PREFIX .. key[1], key[2], key[3] } end

local function readable(key)
  local first = key[3] and select(2, next(key[3]))
  local what = key[2]:gsub("^client%.", ""):gsub("[_.]", " ")
  return first and what .. " " .. tostring(first) or what
end

-- Every key in one list to search; enter does it.
local function offer_all()
  local items = {}
  for i, key in ipairs(KEYS) do items[i] = { id = tostring(i), title = readable(key), detail = key[1]:gsub(">", " ") .. "" } end
  local chosen = KEYS[tonumber(rex.ui.pick{ title = "All keys", placeholder = "Search the keys", items = items } or 0)]
  if not chosen then return end
  if chosen[2]:find(".", 1, true) then rex.client.queue(chosen[2], chosen[3]) else rex.invoke(chosen[2], chosen[3]) end
end

local GLYPHS = { cmd = "⌘", ctrl = "⌃", shift = "⇧", alt = "⌥" }

-- "⌘⇧P": an action's first key without ctrl+\ before it; nil without one.
function M.glyphs_of(action)
  for _, keys in ipairs({ KEYS, REX_KEYS }) do
    for _, key in ipairs(keys) do
      if key[2] == action and not key[1]:find(">", 1, true) then
        return (key[1]:gsub("[^+]+", function(part) return GLYPHS[part] or part:upper() end):gsub("%+", ""))
      end
    end
  end
  return nil
end

function M.bind_all()
  rex.action{ name = "all_keys", title = "All keys…", run = offer_all }
  for _, key in ipairs(KEYS) do rex.bind(key[1], key[2], key[3]) end
end

return M
