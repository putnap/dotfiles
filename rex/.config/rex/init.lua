-- Rex on the Mac: every session lives here, its terminals on any machine, the tree beside each.
local tree = require("tree.names")
local chat = require("chat")
local tools = require("tools")
local panes = require("panes")

-- As ssh knows them. A machine needs only Rex installed, not this file.
for _, machine in ipairs({ "devbox", "papulab" }) do
  rex.host{ label = machine, endpoint = "ssh://" .. machine }
end

rex.plugin{ name = "tree", module = "tree.sidebar" }

local function call(result, problem)
  if problem then error(problem, 0) end
  return result
end

local function in_focus(ctx)
  local view = call(rex.session.view{ session_id = ctx.session_id })
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == view.active_window_id then return window.focused_block_id end
  end
  return nil
end

-- Asks the tree about the terminal in focus. It learns of a new focus only a moment later, so it is told the one there
-- is now.
local function ask_tree(ctx, method, args)
  args.focused = in_focus(ctx)
  for _, block in ipairs(call(rex.session.list_blocks{ session_id = ctx.session_id }).blocks) do
    if block.flavor == tree.KEEPER then return call(rex.block(block.block_id):call(method, args)) end
  end
  error("this session has no tree yet", 0)
end

-- The terminal in focus. The tree hears nothing of a plain cd, so the terminal itself is asked for its folder.
local function this_terminal(ctx)
  local here = ask_tree(ctx, "here", {})
  local terminal = here.block and rex.block(here.block)
  local running = terminal and (terminal:call("process", {}) or {}).foreground
  here.cwd = running and running.cwd or here.cwd
  return here
end

local function go_to(terminal)
  call(rex.session.focus_block{ session_id = terminal.session, block_id = terminal.block })
  rex.client.queue("session.select", { session_id = terminal.session, window_id = terminal.window })
end

local function open_tab(ctx, here, terminal)
  call(rex.session.new_window{ session_id = ctx.session_id, layout = tree.beside_sidebar(terminal, here.tree_share) })
end

-- What the tree does itself, with a popup or in the app that shows it.
local ASKS = {
  { "search", "Go to a chat…" }, { "past_sessions", "Past sessions: resume or fork one…" },
  { "new_chat", "New chat…" }, { "new_shell", "New shell…" }, { "new_project", "New project…" },
  { "rename_project", "Rename project…" }, { "pin", "Pin or unpin this chat" }, { "menu", "What to do with this chat…" },
  { "review", "Review this chat's changes, or close the review" }, { "answer_notes", "Have the chat answer the review's notes" },
  { "pull_request", "Open the pull request" }, { "issue", "Open the Linear issue" },
  { "issues", "Linear issues…" }, { "issue_beside", "Show this chat's Linear issue beside it" },
  { "pick_worktree", "Open or make a worktree…" }, { "remove_worktree", "Delete this worktree…" },
  { "prefix_keys", "The keys after ctrl+\\…" },
  { "show_or_hide_panel", "Show or hide the project panel" }, { "files", "Show or hide this chat's files" },
}
for _, asks in ipairs(ASKS) do
  rex.action{ name = asks[1], title = asks[2], run = function(ctx) ask_tree(ctx, "ask", { what = asks[1] }) end }
end

-- by: how many places on; the project's number for tree_project.
local GOES = {
  { "tree_step", "step", "Next chat in the tree", { by = "integer" } },
  { "tree_step_inbox", "step_inbox", "Next chat that wants you", { by = "integer" } },
  { "tree_project", "project", "Go to a project", { by = "integer" } },
  { "tree_step_project", "step_project", "Next project", { by = "integer" } },
  { "tree_next_waiting", "next_waiting", "Go to the next chat that waits for you", {} },
  { "tree_latest_waiting", "latest_waiting", "Go to the chat that came to want you last", {} },
}
for _, goes in ipairs(GOES) do
  local name, to, title, args = goes[1], goes[2], goes[3], goes[4]
  rex.action{
    name = name, title = title, args = args, repeats = args.by ~= nil,
    run = function(ctx, given)
      local terminal = ask_tree(ctx, "go", { to = to, by = given.by }).terminal
      if terminal then go_to(terminal) end
    end,
  }
end

rex.action{
  name = "tree_toggle", title = "Narrow or widen the tree",
  run = function(ctx) ask_tree(ctx, "toggle", {}) end,
}

rex.action{
  name = "swap_pane", title = "Swap this pane with the one beside it", args = { direction = "string" }, repeats = true,
  run = function(ctx, given) panes.swap(ctx.session_id, in_focus(ctx), given.direction) end,
}

rex.action{
  name = "next_pane", title = "Next pane", repeats = true,
  run = function(ctx) panes.go_to_next(ctx.session_id, in_focus(ctx)) end,
}

rex.action{
  name = "last_pane", title = "The pane you were in before, and back",
  run = function(ctx)
    local last = panes.go_to_last(ctx.session_id, in_focus(ctx))
    if last then rex.client.queue("session.select", { session_id = last.session_id, window_id = last.window_id }) end
  end,
}

for name, title in pairs({ focus_pane = "Go to the pane beside this one", resize_pane = "Move this pane's border" }) do
  rex.action{
    name = name, title = title, args = { direction = "string" }, repeats = true,
    run = function(ctx, given) panes.UNLESS_NEOVIM[name](ctx.session_id, in_focus(ctx), given.direction) end,
  }
end

-- A session in a worktree asks to delete the worktree with it, as in herdr.
local function close_session(ctx, here)
  if here.in_worktree then ask_tree(ctx, "ask", { what = "close_worktree" }) else rex.client.queue("session.close") end
end

local function is_only_terminal(ctx, terminal)
  local own = 0
  for _, block in ipairs(call(rex.session.list_blocks{ session_id = ctx.session_id }).blocks) do
    if block.flavor ~= tree.KEEPER and not tree.is_ours(block) then own = own + 1 end
  end
  return own == 1 and in_focus(ctx) == terminal
end

-- What floats over a tab goes alone.
rex.action{
  name = "close_tab", title = "Close the tab",
  run = function(ctx)
    for _, block in ipairs(call(rex.session.list_blocks{ session_id = ctx.session_id }).blocks) do
      if block.block_id == ctx.block_id and tree.floats(block) then
        return call(rex.call("block.close", { session_id = ctx.session_id, block_id = ctx.block_id }))
      end
    end
    rex.client.queue("client.tab.close")
  end,
}

-- Each gets the terminal in focus, as the tree's `here` tells it.
local WITH_THIS_TERMINAL = {
  { "close_session", "Close this session, and its worktree if you say so", close_session },
  -- With its last pane a session closes.
  { "close_pane", "Close this pane", function(ctx, here)
    if is_only_terminal(ctx, here.block) and here.in_worktree then close_session(ctx, here) else rex.client.queue("pane.close") end
  end },
  { "new_tab", "New tab here", function(ctx, here) open_tab(ctx, here, { host = here.host, cwd = here.cwd }) end },
  { "claude_in_tab", "Claude in a new tab here", function(ctx, here) open_tab(ctx, here, { host = here.host, cwd = here.cwd, command = { "claude" } }) end },
  { "claude_beside", "Claude beside this pane", function(ctx, here) chat.beside(ctx, here, { host = here.host, cwd = here.cwd, command = { "claude" } }, "right") end },
  { "fork_beside", "Fork this chat beside it", function(ctx, here) chat.beside(ctx, here, chat.fork_of(here), "right") end },
  { "fork_in_tab", "Fork this chat into a tab", function(ctx, here) open_tab(ctx, here, chat.fork_of(here)) end },
  { "rename_chat", "Rename this Claude session…", function(_, here) chat.rename(here) end },
  { "chat_terminal", "The chat's terminal, and back", function(ctx, here)
    local other = chat.next_terminal(ctx, here)
    if other then call(rex.session.focus_block{ session_id = ctx.session_id, block_id = other })
    else open_tab(ctx, here, { host = here.host, cwd = here.cwd }) end
  end },
  { "lazygit", "lazygit", function(ctx, here) tools.open(ctx, { host = here.host, cwd = here.cwd, command = { "lazygit" } }) end },
  { "github_dashboard", "GitHub dashboard", function(ctx, here) tools.open(ctx, { host = here.host, cwd = here.cwd, command = { "gh-dash" } }) end },
  { "artifacts", "The agents' pages…", function(ctx) tools.artifacts(ctx) end },
}
for _, does in ipairs(WITH_THIS_TERMINAL) do
  rex.action{ name = does[1], title = does[2], run = function(ctx) does[3](ctx, this_terminal(ctx)) end }
end

-- Rex's own split starts on this Mac, whatever machine the pane beside it is on.
rex.action{
  name = "split", title = "New pane here", args = { direction = "string" },
  run = function(ctx, given)
    local here = this_terminal(ctx)
    local where = given.direction == "auto" and chat.best_split(here) or given.direction
    chat.beside(ctx, here, { host = here.host, cwd = here.cwd }, where)
  end,
}

-- The app keeps its settings itself, so this is run once on each Mac. Balancing splits would undo
-- the tree's width.
local HERDR_LOOK = {
  { "client.setting.interface.appearance.style", "glass" },
  { "client.setting.interface.appearance.tint", true },
  { "client.setting.interface.toolbar.layout", "above" },
  { "client.setting.interface.toolbar.auto_hide_toolbar", "always_show" },
  { "client.setting.interface.panes.headers", "hidden" },
  { "client.setting.interface.panes.density", "compact" },
  { "client.setting.interface.splits_focus.autobalance", false },
  -- A click gives the tree the focus for a moment. Whatever looks different on the pane in focus, or on its tab, blinks then.
  { "client.setting.interface.inactive_panes.content_opacity", 100 },
  { "client.setting.interface.inactive_panes.surface_opacity", 100 },
  { "client.setting.interface.tabs.count", 0 },
  { "client.setting.terminal.titles.prefer_generated", false },
  -- Text as in ~/.config/ghostty/config. The line height is the percent added to a line.
  { "client.setting.terminal.typography.font", "Maple Mono NF" },
  { "client.setting.terminal.typography.size", 13 },
  { "client.setting.terminal.typography.line_height", 20 },
  { "client.setting.terminal.advanced_fonts.smoothing", true },
  { "client.setting.terminal.colors.display_p3", true },
  -- What can follow ctrl+\, as herdr's list of it.
  { "client.setting.terminal.keyboard.sequence_hints", true },
}

-- Glass one can see through, in panes too. No action sets these yet: Rex reads them as it starts.
local SEE_THROUGH = {
  { "rex.developer-mode-enabled", "-bool", "true" },
  { "Workspace.experiments.isAdvancedAppearanceEnabled", "-bool", "true" },
  { "Workspace.usesAdvancedCustomization", "-bool", "true" },
  { "Workspace.windowTransparencyPercent", "-int", "20" },
  -- What is behind a window distracts when one can make it out: as blurred as Rex can, in fainter colors.
  { "Workspace.windowBlurPercent", "-int", "200" },
  { "Workspace.windowSaturationPercent", "-int", "50" },
}

-- Rex has no Catppuccin of its own; it can import Ghostty's.
local CATPPUCCIN = "/Applications/Ghostty.app/Contents/Resources/ghostty/themes/Catppuccin Mocha"

rex.action{
  name = "herdr_look", title = "herdr look",
  description = "Your font and theme, tabs above, without Rex's sidebar and pane headers; the glass once Rex is opened anew",
  run = function()
    for _, setting in ipairs(HERDR_LOOK) do rex.client.queue(setting[1], { value = setting[2] }) end
    rex.client.queue("client.theme.import", { path = CATPPUCCIN })
    for _, setting in ipairs(SEE_THROUGH) do rex.exec({ "defaults", "write", "com.superlogical.rex", table.unpack(setting) }) end
  end,
}

require("keys").bind_all()
