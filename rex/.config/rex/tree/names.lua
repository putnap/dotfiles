-- What init.lua and the plugin, two processes, both need to know about a tab's shape.
local M = {}

M.SHELL = "com.superlogical.terminal.shell"
-- Rex's own file browser.
M.FILES = "com.superlogical.fs.browser"
-- The tree's pane is a terminal of this label.
M.TREE = "tree"
-- So is the project panel's, on the right of a project's main chat (panel.lua).
M.PANEL = "tree-panel"
-- And the pane that floats over a tab to ask something (popup.lua).
M.POPUP = "tree-popup"
-- Or one that runs a program over the tab (tools.lua), which stays when the plugin starts anew.
M.TOOL = "tree-tool"
-- A block that shows nothing and is in no tab: init.lua can ask the plugin only through a block of the plugin's.
M.KEEPER = "dev.putna.tree.keeper"
-- A new tab's share for the tree until windows.lua sets its width in columns.
M.FIRST_SHARE = 0.12

M.FOLDER = debug.getinfo(1, "S").source:match("^@?(.*)/[^/]*$")
M.PANE_PROGRAM = M.FOLDER .. "/pane.pl"

-- Rex lists sessions by their name alone, so a chat's says which it is after its project: "Orders › Fix the rounding".
local BETWEEN = " › "

function M.session_name(project, title)
  return title and project .. BETWEEN .. title or project
end

function M.project_of(session_name)
  return session_name:match("^(.-)" .. BETWEEN) or session_name
end

-- A tab may close between the read that found it and this question: then the answer is empty.
function M.ask(block, method, args)
  local handle = rex.block(block)
  return handle and handle:call(method, args or {}) or {}
end

-- "" when there is no such file.
function M.text_of(path)
  local file = io.open(path)
  local text = file and file:read("*a") or ""
  if file then file:close() end
  return text
end

-- How wide a terminal of this size is.
function M.pixels(size)
  return (size.columns or 0) * (size.cell_width_px or 0)
end

local OURS = { [M.TREE] = true, [M.PANEL] = true, [M.POPUP] = true, [M.TOOL] = true }

-- One of the tree's own, not a terminal of yours.
function M.is_ours(block)
  return block.flavor == M.SHELL and OURS[block.label] == true
end

function M.floats(block)
  return block.label == M.POPUP or block.label == M.TOOL
end

-- side: where in the tab it is, left or right.
local function drawn_pane(label, side)
  return { block = { flavor = M.SHELL, label = label, options = { shell = "none", command = { "/usr/bin/perl", M.PANE_PROGRAM, side } } } }
end

function M.tree_pane()
  return drawn_pane(M.TREE, "left")
end

function M.panel_pane()
  return drawn_pane(M.PANEL, "right")
end

local function labelled_in(window, label)
  for _, layer in ipairs(window.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if block.flavor == M.SHELL and block.label == label then return block.block_id end
    end
  end
  return nil
end

function M.popup_in(window)
  return labelled_in(window, M.POPUP)
end

function M.tool_in(window)
  return labelled_in(window, M.TOOL)
end

function M.sidebar_in(window)
  return labelled_in(window, M.TREE)
end

function M.panel_in(window)
  return labelled_in(window, M.PANEL)
end

-- share: the tree's of the tab, as every other tab has it; nil before that is known.
function M.beside_sidebar(terminal, share)
  local shell = { flavor = M.SHELL, host = terminal.host, options = { cwd = terminal.cwd, command = terminal.command } }
  return { split = {
    direction = "horizontal", ratio = share or M.FIRST_SHARE,
    before = M.tree_pane(),
    after = { block = shell },
  } }
end

function M.first_terminal(session)
  local view = rex.session.view{ session_id = session } or {}
  for _, layer in ipairs(view.windows and view.windows[1] and view.windows[1].layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if not M.is_ours(block) then return block.block_id end
    end
  end
  return nil
end

return M
