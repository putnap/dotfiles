-- A file path clicked in a chat's reply (rex/.config/rex/open-paths) opens in the Neovim of the same tab and machine,
-- or in one that floats over the tab. The chat says only the id of a request: the path is in a file on its machine, which
-- rex-to-nvim reads there (agents/.local/bin/rex-to-nvim).
local names = require("tree.names")
local rows = require("tree.rows")
local background = require("tree.background")
local tools = require("tools")

local M = {}

local REX_TO_NVIM = 'exec "$HOME/.local/bin/rex-to-nvim" "$@"'
-- A Neovim on a far machine takes a moment to open the file and say so.
local SHOWN_WITHIN = 15

local function rex_to_nvim(...)
  return { "sh", "-c", REX_TO_NVIM, "sh", ... }
end

local function machine_of(shared, terminal)
  for _, machine in ipairs(shared.machines) do
    if machine.label == terminal.machine then return machine end
  end
  return nil
end

-- { block, pid }; nil without one.
local function neovim_beside(shared, chat)
  for _, terminal in ipairs(shared.terminals) do
    if terminal.window == chat.window and terminal.machine == chat.machine and terminal.reachable then
      local running = names.ask(terminal.block, "process").foreground or {}
      if running.name == "nvim" then return { block = terminal.block, pid = running.pid } end
    end
  end
  return nil
end

-- asked: { [a Neovim's block] = when it was sent a file }: only such a one may take the focus.
local function open_file(shared, asked, chat, id)
  local neovim = neovim_beside(shared, chat)
  if not neovim then return tools.open({ session_id = chat.session }, { host = chat.host, command = rex_to_nvim("--float", id) }) end
  asked[neovim.block] = rex.time.now()
  background.start(background.on(machine_of(shared, chat), rex_to_nvim("--in", id, tostring(neovim.pid))), SHOWN_WITHIN, "/dev/null")
end

-- An agent's page is for the browser, which is on this Mac.
local function open_page(shared, _, chat, id)
  local machine = machine_of(shared, chat)
  local words = { "/bin/bash", names.FOLDER .. "/page.sh", machine.label, machine.ssh or "" }
  for _, word in ipairs(background.on(machine, rex_to_nvim("--page", id))) do words[#words + 1] = word end
  background.start(words, 60, "/dev/null")
end

local OPENS = { file = open_file, page = open_page }

-- Any program can print such a record, and so can a file shown in a shell. Claude prints none of what it reads.
local function is_chat(terminal)
  return terminal ~= nil and rows.group(terminal) ~= "shell"
end

function M.listen(shared)
  local asked = {}
  rex.on("terminal.program_status_changed", function(_, event)
    local kind, id = (event.id or ""):match("^open%-(%l+)/(%x+)$")
    local chat = shared.terminal_named(event.block_id)
    if not OPENS[kind] or #id ~= 32 or not is_chat(chat) then return end
    if chat.machine == "local" then kind = "file" end
    OPENS[kind](shared, asked, chat, id)
  end)
  rex.on("terminal.program_status_changed", function(ctx, event)
    if event.id ~= "neovim-shown/here" or not asked[event.block_id] then return end
    local is_ours = rex.time.now() - asked[event.block_id] < SHOWN_WITHIN
    asked[event.block_id] = nil
    if is_ours then rex.session.focus_block{ session_id = ctx.session_id, block_id = event.block_id } end
  end)
end

return M
