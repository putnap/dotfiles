-- The rows as lines of text, in herdr's look: Catppuccin Mocha, a chat's place under its title.
local M = {}

local COLORS = {
  background = "#181825", selected = "#313244", text = "#cdd6f4", muted = "#a6adc8", dim = "#6c7086",
  blocked = "#fab387", working = "#89b4fa", done = "#a6e3a1", idle = "#6c7086", shell = "#6c7086",
}
local MACHINE_WHEEL = { "#5b8def", "#e3814f", "#3fae6a", "#d9649a", "#22a99a", "#8b7cf6" }
local SPINNER = { "⣤⣀", "⣀⣤", "⣀⣀", "⣀⣤" }
local MARKS = { blocked = "⣀⠦", done = "✓ ", idle = "⣀⣀", shell = "› " }

local function style(color, background, bold)
  return rex.tui.style{ fg = color, bg = background, bold = bold }
end

local function mark(group, tick)
  if group == "working" then return SPINNER[tick % #SPINNER + 1] end
  return MARKS[group]
end

local function age(seconds)
  if seconds < 60 then return "<1m" end
  if seconds < 3600 then return math.floor(seconds / 60) .. "m" end
  return math.floor(seconds / 3600) .. "h"
end

-- "pickitoo · eng-7284": a worktree's repository, then its own folder; else the folder alone.
function M.place(folder)
  local repository, worktree = folder:match("([^/]+)/%.claude/worktrees/([^/]+)")
  if repository then return repository .. " · " .. worktree end
  return folder:match("([^/]+)/*$") or folder
end

local function where(terminal)
  return " · " .. (terminal.reachable and M.place(terminal.folder) or "unreachable")
end

local function machine_color(machine, machines)
  for i, known in ipairs(machines) do
    if known.label == machine then return MACHINE_WHEEL[(i - 1) % #MACHINE_WHEEL + 1] end
  end
  return COLORS.dim
end

local function project_lines(row, width)
  local right = row.waiting and { color = COLORS[row.waiting.group], text = "● " .. row.waiting.count }
  return {
    { spans = {} },
    { row = row, right = right, spans = { { COLORS.dim, row.closed and " ▸ " or " ▾ " }, { COLORS.text, rex.text.truncate(row.name, width - 10), true } } },
  }
end

local function state_lines(row)
  return { { row = row, right = { color = COLORS.dim, text = row.count .. (row.closed and " ▸" or " ▾") }, spans = { { COLORS.muted, "   " .. row.name } } } }
end

local function chat_title(terminal)
  if terminal.title ~= "" then return terminal.title end
  return terminal.message or terminal.program or "terminal"
end

local function chat_lines(row, width, context)
  local terminal = row.terminal
  local since = row.group == "working" and context.since[terminal.block]
  local right = since and { color = COLORS.working, text = age(context.now - since) }
  local receded = row.group == "idle" and not row.here
  local lines = {
    { row = row, right = right, spans = {
      { COLORS[row.group], "   " .. mark(row.group, context.tick) .. " " },
      { receded and COLORS.muted or COLORS.text, rex.text.truncate(chat_title(terminal), width - 6 - (right and 5 or 1)) },
    } },
    { row = row, spans = {
      { machine_color(terminal.machine, context.machines), "      " .. terminal.machine },
      { COLORS.dim, rex.text.truncate(where(terminal), width - 7 - rex.text.width(terminal.machine)) },
    } },
  }
  if terminal.reason then
    table.insert(lines, 2, { row = row, spans = { { COLORS.blocked, "      " .. rex.text.truncate(terminal.reason, width - 7) } } })
  end
  return lines
end

local function shell_lines(row, width, context)
  local terminal = row.terminal
  return { { row = row, spans = {
    { COLORS.shell, "   " .. MARKS.shell .. " " },
    { machine_color(terminal.machine, context.machines), terminal.machine },
    { COLORS.muted, rex.text.truncate(where(terminal), width - 7 - rex.text.width(terminal.machine)) },
  } } }
end

-- Narrowed, the tree is a strip of the chats' states.
local function narrow_lines(row, _, context)
  if not row.terminal or row.kind == "shell" then return {} end
  return { { row = row, spans = { { COLORS[row.group], " " .. mark(row.group, context.tick) } } } }
end

local LINES = { project = project_lines, state = state_lines, chat = chat_lines, shell = shell_lines }
local NARROWER_THAN = 16

-- context: { tick, now, since = { block = when it began working }, machines }.
function M.lines(rows, width, context)
  local lines = {}
  for _, row in ipairs(rows) do
    local draw = width < NARROWER_THAN and narrow_lines or LINES[row.kind]
    for _, line in ipairs(draw(row, width, context)) do lines[#lines + 1] = line end
  end
  return lines
end

local function background_of(row, drop_on)
  if not row then return COLORS.background end
  local lit = row.here
  if drop_on then lit = row.kind == "project" and row.project == drop_on end
  return lit and COLORS.selected or COLORS.background
end

-- drop_on: the project a dragged chat is over, lit instead of the terminal in focus.
function M.paint(frame, lines, top, drop_on)
  frame:fill(style(COLORS.text, COLORS.background))
  for y = 1, math.min(frame.height, #lines - top + 1) do
    local line = lines[top + y - 1]
    local background = background_of(line.row, drop_on)
    frame:row(y):fill(style(COLORS.text, background))
    local x = 1
    for _, span in ipairs(line.spans) do x = frame:print(x, y, style(span[1], background, span[3])(span[2])) end
    if line.right then frame:print_right(y, style(line.right.color, background)(line.right.text .. " ")) end
  end
end

return M
