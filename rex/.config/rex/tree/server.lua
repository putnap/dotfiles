-- What the tree is drawn from: every window and terminal of every session, as plain data.
local names = require("tree.names")
local heard = require("tree.heard")

local M = {}

local function terminal(session, window, block, machine_of, ears)
  local reachable = block.availability == nil
  local said = heard.from(ears, block.block_id, reachable)
  return {
    block = block.block_id, window = window.window_id, session = session.session_id, project = session.label,
    host = block.host, machine = block.host and (machine_of[block.host] or "unknown") or "local", reachable = reachable,
    title = said.title, folder = said.folder, program = said.program, state = said.state,
    message = said.message, reason = said.reason,
    tab_requests = said.tab_requests, pixels = said.pixels,
  }
end

local function tiled_layout(window)
  for _, layer in ipairs(window.layers or {}) do
    if layer.kind == "tiled" then return layer.layout end
  end
  return nil
end

local function add_window(found, session, window, machine_of, ears)
  local own = {
    id = window.window_id, session = session.session_id, focused = window.focused_block_id,
    sidebar = names.sidebar_in(window), layout = tiled_layout(window), terminals = {},
  }
  for _, layer in ipairs(window.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if block.flavor ~= names.SIDEBAR then own.terminals[#own.terminals + 1] = block.block_id end
      if block.flavor == names.SHELL then
        found.terminals[#found.terminals + 1] = terminal(session, window, block, machine_of, ears)
      end
    end
  end
  found.windows[#found.windows + 1] = own
end

-- The machines a chat can start on: this one, then every one init.lua names.
function M.machines()
  local machines = { { label = "local" } }
  for _, host in ipairs(rex.call("hosts.list", {}).hosts or {}) do
    machines[#machines + 1] = { label = host.label, host = host.id }
  end
  return machines
end

local function machine_names()
  local label_of = {}
  for _, machine in ipairs(M.machines()) do
    if machine.host then label_of[machine.host] = machine.label end
  end
  return label_of
end

-- { sessions = { { id, project, tabs = how many } },
--   windows = { { id, session, layout, focused, sidebar, terminals = { id } } },
--   terminals = { { block, window, session, project, host, machine, folder, title, program, state, message, reason, reachable,
--     tab_requests = { id }, pixels = its width } } }
-- A project is every session of its name: each chat is a session of its own, with tabs of its own.
function M.read(ears)
  local machine_of = machine_names()
  local found = { sessions = {}, windows = {}, terminals = {} }
  for _, session in ipairs(rex.session.list{}.sessions or {}) do
    local view = rex.session.view{ session_id = session.session_id } or {}
    local tabs = view.windows or {}
    found.sessions[#found.sessions + 1] = { id = session.session_id, project = session.label, tabs = #tabs }
    for _, window in ipairs(tabs) do
      add_window(found, session, window, machine_of, ears)
    end
  end
  return found
end

return M
