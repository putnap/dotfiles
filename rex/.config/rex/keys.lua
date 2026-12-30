-- Every key, from herdr-app's keys.json and the ones after its ctrl+\, ~/.config/tmux/tmux.conf and ~/.config/ghostty/config.
-- Those Rex has itself are bound by Rex, and only listed: REX_KEYS.
local panes = require("panes")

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
  -- Rex's own keys for its split, which knows nothing of machines.
  { "cmd+d", "split", { direction = "right" } },
  { "cmd+shift+d", "split", { direction = "down" } },
  { "cmd+enter", "split", { direction = "auto" } },
  { "cmd+shift+left", "split", { direction = "left" } },
  { "cmd+shift+right", "split", { direction = "right" } },
  { "cmd+shift+up", "split", { direction = "up" } },
  { "cmd+shift+down", "split", { direction = "down" } },
  { "ctrl+shift+\\", "split", { direction = "right" } },
  { "ctrl+shift+-", "split", { direction = "down" } },
  { "ctrl+shift+c", "claude_beside" },
  { "ctrl+shift+=", "pane.move_to_new_tab" },
  { "ctrl+shift+w", "pane.close" },
  { "ctrl+h", "focus_pane", { direction = "left" } },
  { "ctrl+j", "focus_pane", { direction = "down" } },
  { "ctrl+k", "focus_pane", { direction = "up" } },
  { "ctrl+l", "focus_pane", { direction = "right" } },
  { "ctrl+shift+left", "resize_pane", { direction = "left" } },
  { "ctrl+shift+right", "resize_pane", { direction = "right" } },
  { "ctrl+shift+up", "resize_pane", { direction = "up" } },
  { "ctrl+shift+down", "resize_pane", { direction = "down" } },
  -- Rex's own know nothing of the tree.
  { "cmd+alt+shift+left", "swap_pane", { direction = "left" } },
  { "cmd+alt+shift+right", "swap_pane", { direction = "right" } },
  { "cmd+alt+shift+up", "swap_pane", { direction = "up" } },
  { "cmd+alt+shift+down", "swap_pane", { direction = "down" } },
  { "ctrl+v", "pane.paste" },
  { "cmd+l", "issues" },
  { "ctrl+shift+l", "issue_beside" },
}

-- Keys Rex has itself, for the list of all keys and the hints of the tree's buttons. No program can ask for them; they are in
-- https://www.superlogical.com/rex/docs under Actions. Those bound above, and copy mode's own, are left out.
local REX_KEYS = {
  { "cmd+shift+p", "client.palette.toggle" },
  { "cmd+,", "client.settings" },
  { "cmd+k", "session.switch" },
  { "cmd+shift+t", "session.undo_close" },
  { "cmd+shift+g", "pane.go_to_directory" },
  { "ctrl+cmd+i", "pane.insert_path" },
  { "ctrl+tab", "client.tab.next" },
  { "ctrl+shift+tab", "client.tab.previous" },
  { "cmd+shift+]", "client.tab.next" },
  { "cmd+shift+[", "client.tab.previous" },
  { "cmd+alt+left", "pane.focus.left" },
  { "cmd+alt+right", "pane.focus.right" },
  { "cmd+alt+up", "pane.focus.up" },
  { "cmd+alt+down", "pane.focus.down" },
  { "cmd+shift+enter", "pane.zoom" },
  { "cmd+alt+enter", "pane.float" },
  { "cmd+alt+m", "pane.minimize_floating" },
  { "cmd+shift+c", "pane.copy_mode.enter" },
  { "cmd+f", "client.find.open" },
  { "cmd+g", "client.find.next" },
  { "cmd+up", "client.prompt.previous" },
  { "cmd+down", "client.prompt.next" },
  { "cmd+pageup", "client.scroll.page_up" },
  { "cmd+pagedown", "client.scroll.page_down" },
  { "cmd+home", "client.scroll.top" },
  { "cmd+end", "client.scroll.bottom" },
  { "cmd+y", "client.quick_look" },
  { "cmd+=", "client.font.increase" },
  { "cmd+-", "client.font.decrease" },
  { "cmd+0", "client.font.reset" },
  { "cmd+alt+t", "client.toolbar.reveal" },
  { "ctrl+cmd+f", "client.window.fullscreen.toggle" },
  { "cmd+shift+w", "client.window.close" },
}

local PREFIX = "ctrl+\\>"
-- In the groups of the popup that lists them (tree/prefix.lua), with herdr's words. Keys that say the same share a row there.
M.AFTER_PREFIX = {
  { name = "Tabs", keys = {
    { "c", "new_tab", says = "new" },
    { "shift+c", "claude_in_tab", says = "new with the agent" },
    { "n", "client.tab.next", says = "next" },
    { "p", "client.tab.previous", says = "previous" },
    { ",", "client.tab.rename", says = "rename" },
    { "shift+t", "client.tab.rename", says = "rename" },
    { "shift+7", "client.tab.close", says = "close" },
    { "shift+x", "client.tab.close", says = "close" },
  } },
  { name = "Spaces", keys = {
    { "s", "search", says = "go to…" },
    { "w", "search", says = "go to…" },
    { "ctrl+o", "search", says = "go to…" },
    { "shift+s", "past_sessions", says = "past sessions" },
    { "shift+n", "new_project", says = "new" },
    { "shift+4", "rename_project", says = "rename" },
    { "shift+w", "rename_project", says = "rename" },
    { "shift+d", "close_session", says = "close" },
    { "ctrl+g", "pick_worktree", says = "new or open worktree" },
    { "ctrl+x", "remove_worktree", says = "remove worktree" },
  } },
  { name = "Panes", keys = {
    { "v", "split", { direction = "right" }, says = "split right" },
    { "\\", "split", { direction = "right" }, says = "split right" },
    { "shift+\\", "split", { direction = "right" }, says = "split right" },
    { "-", "split", { direction = "down" }, says = "split down" },
    { "j", "pane.focus", { direction = "down" }, says = "go down" },
    { "k", "pane.focus", { direction = "up" }, says = "go up" },
    { "l", "pane.focus", { direction = "right" }, says = "go right" },
    { "o", "next_pane", says = "next" },
    { "tab", "next_pane", says = "next" },
    { ";", "last_pane", says = "last" },
    { "shift+k", "swap_pane", { direction = "up" }, says = "swap up" },
    { "shift+j", "swap_pane", { direction = "down" }, says = "swap down" },
    { "shift+[", "swap_pane", { direction = "left" }, says = "swap left" },
    { "shift+]", "swap_pane", { direction = "right" }, says = "swap right" },
    { "z", "pane.zoom", says = "zoom" },
    { "x", "close_pane", says = "close" },
  } },
  { name = "Agent", keys = {
    { "space", "menu", says = "menu" },
    { "m", "pin", says = "pin" },
    { "f", "fork_beside", says = "fork into a pane" },
    { "shift+f", "fork_in_tab", says = "fork into a tab" },
    { "shift+,", "rename_chat", says = "rename the session" },
    { "t", "chat_terminal", says = "its terminal, and back" },
  } },
  { name = "Review", keys = {
    { "r", "review", says = "hunk on/off" },
    { "shift+r", "answer_notes", says = "answer hunk notes" },
  } },
  { name = "Git & links", keys = {
    { "g", "lazygit", says = "lazygit" },
    { "h", "github_dashboard", says = "GitHub dashboard" },
    { "i", "pull_request", says = "pull request" },
    { "shift+i", "issue", says = "Linear issue" },
    { "a", "artifacts", says = "artifacts" },
  } },
  { name = "App", keys = {
    { "ctrl+s", "client.settings", says = "settings" },
    { "ctrl+r", "client.config.reload", says = "reload the config" },
    { "ctrl+\\", "pane.send_key", { key = "ctrl+\\" }, says = "type ctrl+\\" },
    { "/", "all_keys", says = "search these keys" },
    { "shift+/", "prefix_keys", says = "all keys" },
  } },
}
for n = 1, 9 do
  table.insert(M.AFTER_PREFIX[1].keys, { tostring(n), "client.tab.goto", { index = n }, says = "go to tab n" })
  KEYS[#KEYS + 1] = { "ctrl+" .. n, "tree_project", { by = n } }
  REX_KEYS[#REX_KEYS + 1] = { "cmd+" .. n, "client.tab.goto", { index = n } }
end
for _, group in ipairs(M.AFTER_PREFIX) do
  for _, key in ipairs(group.keys) do KEYS[#KEYS + 1] = { PREFIX .. key[1], key[2], key[3] } end
end

local function readable(key)
  local first = key[3] and select(2, next(key[3]))
  local what = key[2]:gsub("^client%.", ""):gsub("[_.]", " ")
  return first and what .. " " .. tostring(first) or what
end

-- Every key in one list to search; enter does it.
local function offer_all()
  local all, items = table.move(REX_KEYS, 1, #REX_KEYS, #KEYS + 1, { table.unpack(KEYS) }), {}
  for i, key in ipairs(all) do items[i] = { id = tostring(i), title = readable(key), detail = key[1]:gsub(">", " ") .. "" } end
  local chosen = all[tonumber(rex.ui.pick{ title = "All keys", placeholder = "Search the keys", items = items } or 0)]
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
  for _, key in ipairs(KEYS) do
    local may_pass = panes.UNLESS_NEOVIM[key[2]]
    -- Only a function can leave a key to the program in the pane.
    if may_pass then rex.bind(key[1], function(ctx) return may_pass(ctx.session_id, ctx.block_id, key[3].direction) end)
    else rex.bind(key[1], key[2], key[3]) end
  end
end

return M
