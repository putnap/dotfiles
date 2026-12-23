-- Rex on the Mac: every session lives here, its terminals on any machine, the tree beside each.
local tree = require("tree.names")

-- As ssh knows them. A machine needs only Rex installed, not this file.
for _, machine in ipairs({ "devbox", "papulab" }) do
  rex.host{ label = machine, endpoint = "ssh://" .. machine }
end

rex.plugin{ name = "tree", module = "tree.sidebar" }

local function call(result, problem)
  if problem then error(problem, 0) end
  return result
end

-- The tree of the tab in view, which knows every other tab's terminals too. It learns of a new focus only each
-- second, so it is told the one there is now.
local function ask_tree(ctx, method, by)
  local view = call(rex.session.view{ session_id = ctx.session_id })
  for _, window in ipairs(view.windows or {}) do
    local sidebar = window.window_id == view.active_window_id and tree.sidebar_in(window)
    if sidebar then return call(rex.block(sidebar):call(method, { focused = window.focused_block_id, by = by })) end
  end
  error("this tab has no tree yet", 0)
end

local function go_to(terminal)
  call(rex.session.focus_block{ session_id = terminal.session, block_id = terminal.block })
  rex.client.queue("session.select", { session_id = terminal.session, window_id = terminal.window })
end

local function open_tab(session, terminal)
  call(rex.session.new_window{ session_id = session, layout = tree.beside_sidebar(terminal) })
end

local function project_of(ctx)
  return call(rex.session.view{ session_id = ctx.session_id }).label
end

-- A chat is a session of its own, named for its project: the tree groups them by that name.
local function start(project, terminal)
  local session = call(rex.session.create{ label = project, initial_windows = { { layout = tree.beside_sidebar(terminal) } } })
  rex.client.queue("session.select", { session_id = session.session_id })
end

-- "Where": every folder a terminal is in now, and each machine's home.
local function pick_place(ctx, title)
  local places, items = ask_tree(ctx, "places").places, {}
  for i, place in ipairs(places) do
    items[i] = { id = tostring(i), title = place.name, subtitle = place.machine .. " · " .. place.folder, icon = "folder" }
  end
  local chosen = rex.ui.pick{ title = title, placeholder = "Machine or folder", items = items }
  return chosen and places[tonumber(chosen)]
end

rex.action{
  name = "new_chat", title = "New chat…",
  run = function(ctx)
    local place = pick_place(ctx, "New chat in")
    if place then start(project_of(ctx), { host = place.host, cwd = place.folder, command = { "claude" } }) end
  end,
}

rex.action{
  name = "new_shell", title = "New shell…",
  run = function(ctx)
    local place = pick_place(ctx, "New shell in")
    if place then start(project_of(ctx), { host = place.host, cwd = place.folder }) end
  end,
}

rex.action{
  name = "new_tab", title = "New tab here",
  run = function(ctx) open_tab(ctx.session_id, ask_tree(ctx, "here")) end,
}

-- A project starts as one session, a shell at home.
rex.action{
  name = "new_project", title = "New project…",
  run = function()
    local name = rex.ui.input{ title = "New project", placeholder = "Name" }
    if name and name ~= "" then start(name, {}) end
  end,
}

rex.action{
  name = "rename_project", title = "Rename project…",
  run = function(ctx)
    local project = project_of(ctx)
    local name = rex.ui.input{ title = "Rename project", placeholder = project }
    if not name or name == "" then return end
    for _, session in ipairs(call(rex.session.list{}).sessions) do
      if session.label == project then call(rex.session.set_label{ session_id = session.session_id, label = name }) end
    end
  end,
}

rex.action{
  name = "tree_step", title = "Next chat in the tree", args = { by = "integer" }, repeats = true,
  run = function(ctx, args)
    local terminal = ask_tree(ctx, "step", args.by).terminal
    if terminal then go_to(terminal) end
  end,
}

rex.action{
  name = "tree_next_waiting", title = "Go to the next chat that waits for you",
  run = function(ctx)
    local terminal = ask_tree(ctx, "next_waiting").terminal
    if not terminal then error("no chat waits for you", 0) end
    go_to(terminal)
  end,
}

rex.action{
  name = "tree_toggle", title = "Narrow or widen the tree",
  run = function(ctx) ask_tree(ctx, "toggle") end,
}

-- The app keeps its settings itself, so this is run once on each Mac. Balancing splits would undo
-- the tree's width.
local HERDR_LOOK = {
  { "client.setting.interface.toolbar.layout", "above" },
  { "client.setting.interface.toolbar.auto_hide_toolbar", "always_show" },
  { "client.setting.interface.panes.headers", "hidden" },
  { "client.setting.interface.panes.density", "compact" },
  { "client.setting.interface.splits_focus.autobalance", false },
  -- Text as in ~/.config/ghostty/config. The line height is the percent added to a line.
  { "client.setting.terminal.typography.font", "Maple Mono NF" },
  { "client.setting.terminal.typography.size", 13 },
  { "client.setting.terminal.typography.line_height", 20 },
  { "client.setting.terminal.advanced_fonts.smoothing", true },
  { "client.setting.terminal.colors.display_p3", true },
}

-- Rex has no Catppuccin of its own; it can import Ghostty's.
local CATPPUCCIN = "/Applications/Ghostty.app/Contents/Resources/ghostty/themes/Catppuccin Mocha"

rex.action{
  name = "herdr_look", title = "herdr look",
  description = "Your font and theme, tabs above, without Rex's sidebar and pane headers",
  run = function()
    for _, setting in ipairs(HERDR_LOOK) do rex.client.queue(setting[1], { value = setting[2] }) end
    rex.client.queue("client.theme.import", { path = CATPPUCCIN })
  end,
}

-- herdr's keys.
rex.bind("cmd+n", "new_chat")
rex.bind("cmd+shift+n", "new_shell")
rex.bind("cmd+t", "new_tab")
rex.bind("cmd+b", "tree_toggle")
rex.bind("cmd+e", "tree_next_waiting")
rex.bind("shift+down", "tree_step", { by = 1 })
rex.bind("shift+up", "tree_step", { by = -1 })

-- tmux's keys, from ~/.config/tmux/tmux.conf. Its prefix is ctrl+\, and shift+up and shift+down stay the tree's.
rex.bind("ctrl+\\>ctrl+\\", "pane.send_key", { key = "ctrl+\\" })
rex.bind("ctrl+\\>r", "client.config.reload")
rex.bind("shift+left", "client.tab.previous")
rex.bind("shift+right", "client.tab.next")
rex.bind("ctrl+\\>-", "pane.split", { direction = "down" })
rex.bind("ctrl+\\>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+\\>\\", "pane.split", { direction = "right" })
rex.bind("ctrl+shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+shift+-", "pane.split", { direction = "down" })
rex.bind("ctrl+shift+=", "pane.move_to_new_tab")
rex.bind("ctrl+\\>shift+t", "client.tab.rename")
rex.bind("ctrl+\\>shift+w", "rename_project")
rex.bind("ctrl+\\>shift+k", "pane.move", { direction = "up" })
rex.bind("ctrl+\\>shift+j", "pane.move", { direction = "down" })

require("panes").bind_keys()

-- Ghostty's keys, from ~/.config/ghostty/config.
rex.bind("ctrl+v", "pane.paste")
