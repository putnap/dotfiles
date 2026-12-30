-- What the tree's buttons, menus and keys do to chats and projects. shared: the plugin's state (sidebar.lua). window: the
-- tab it was asked in, as server.lua tells it; the app that shows its tree is asked to follow.
local names = require("tree.names")
local windows = require("tree.windows")
local rows = require("tree.rows")
local chats = require("tree.chats")
local git = require("tree.git")
local work = require("tree.work")
local look = require("tree.look")
local popup = require("tree.popup")
local background = require("tree.background")

local M = {}

local function complain(problem, about)
  if problem then rex.log("warn", "tree: " .. about .. ": " .. problem) end
end

function M.focus(terminal)
  local _, problem = rex.session.focus_block{ session_id = terminal.session, block_id = terminal.block }
  complain(problem, "could not focus " .. terminal.title)
end

-- A click doesn't say which app it came from, but the app that shows a tree owns it.
function M.ask_app(window, action, args)
  local viewer = window and names.ask(window.sidebar, "size").owner
  if not viewer then return end
  local _, problem = rex.call("client.perform", { client_id = viewer, action = action, args = args })
  complain(problem, "the app could not do " .. action)
end

function M.go_to(shared, window, terminal)
  local from = window and shared.last_focused[window.id]
  shared.arrive(from, terminal)
  M.focus(terminal)
  if window and window.session ~= terminal.session then
    M.ask_app(window, "session.select", { session_id = terminal.session, window_id = terminal.window })
    -- The click left the tree in focus; whoever comes back wants the chat beside it.
    rex.session.focus_block{ session_id = window.session, block_id = from }
  end
end

local function machine_named(shared, label)
  for _, machine in ipairs(shared.machines) do
    if machine.label == label then return machine end
  end
  return nil
end

-- A chat is a session of its own, named for its project. terminal: { host, cwd, command }. Answers its terminal's block.
local function start(shared, window, project, terminal)
  local session, problem = rex.session.create{ label = project, initial_windows = { { layout = names.beside_sidebar(terminal, windows.held_share(shared.widths)) } } }
  if not session then
    background.notify("Could not start in " .. project, problem)
    return nil
  end
  M.ask_app(window, "session.select", { session_id = session.session_id })
  return names.first_terminal(session.session_id)
end
M.start = start

-- "first<TAB>second" lines, those of the machine in focus first.
local function lines_of(pairs_of, near)
  local first, others = {}, {}
  for _, pair in ipairs(pairs_of) do table.insert(pair[1] == near and first or others, pair[1] .. "\t" .. pair[2]) end
  for _, line in ipairs(others) do first[#first + 1] = line end
  return table.concat(first, "\n")
end

-- A chat in a worktree says its repository: the new one starts there.
local function folder_to_start_in(shared, terminal)
  local checkout = git.of(shared.git, terminal)
  return checkout and checkout.main or terminal.folder
end

local function place_in_focus(shared, window)
  return shared.terminal_named(shared.last_terminal[window.id]) or { machine = "local", folder = "" }
end

-- Where a project's main chat runs, or ran.
local function place_of_main(shared, project)
  local main = shared.store.main[project]
  return main and (shared.terminal_named(main) or shared.store.chats[main])
end

-- near: { machine, folder }, offered first. on_place(host, folder)
local function ask_for_place(shared, window, title, near, on_place)
  local machines, used = {}, { { near.machine, folder_to_start_in(shared, near) } }
  for _, machine in ipairs(shared.machines) do machines[#machines + 1] = { machine.label, machine.ssh or "" } end
  for _, terminal in ipairs(shared.terminals) do used[#used + 1] = { terminal.machine, folder_to_start_in(shared, terminal) } end
  popup.ask(shared.popup, window, { "chat", title, lines_of(machines, near.machine), lines_of(used, near.machine) }, function(answer)
    local label, folder = answer:match("^(.-)\t(.*)$")
    local machine = machine_named(shared, label)
    if machine then on_place(machine.host, folder) end
  end)
end

function M.new_chat(shared, window, project)
  local title = project == rows.NO_PROJECT and "New chat" or "New chat in " .. project
  local near = place_of_main(shared, project) or place_in_focus(shared, window)
  ask_for_place(shared, window, title, near, function(host, folder)
    start(shared, window, project, { host = host, cwd = folder, command = { "claude" } })
  end)
end

function M.new_shell(shared, window, project)
  ask_for_place(shared, window, "New shell", place_in_focus(shared, window), function(host, folder) start(shared, window, project, { host = host, cwd = folder }) end)
end

local function lines_of_machines(shared)
  local lines = {}
  for i, machine in ipairs(shared.machines) do lines[i] = machine.label .. "\t" .. (machine.ssh or "") end
  return table.concat(lines, "\n")
end

local LARGE = { 0.1, 0.1, 0.8, 0.75 }

local function ask_about_worktree(shared, window, what, terminal, on_answer)
  popup.ask(shared.popup, window, { what, lines_of_machines(shared), terminal.machine, terminal.folder, script = "worktree.sh", bounds = LARGE }, on_answer)
end

local function terminal_in(shared, machine, checkout)
  for _, terminal in ipairs(shared.terminals) do
    local own = git.of(shared.git, terminal)
    if terminal.machine == machine and (own and own.top or terminal.folder) == checkout then return terminal end
  end
  return nil
end

local IN_LOGIN_SHELL = [[setup=$1; shift; exec "${SHELL:-/bin/zsh}" -lic "$setup; exec \"\$@\"" sh "$@"]]
local LOGIN_SHELL = { "/bin/sh", "-c", 'exec "$SHELL" -l' }

-- What a repository sets a new worktree up with, in a login shell for its programs, then the command, or a shell for nil.
local function after_setup(setup, command)
  if setup == "" then return command end
  local words = { "/bin/sh", "-c", IN_LOGIN_SHELL, "sh", setup }
  for _, word in ipairs(command or LOGIN_SHELL) do words[#words + 1] = word end
  return words
end

-- To the terminal that is there already, else to a new one of this project. worktree: { machine, folder, setup }.
function M.open_worktree(shared, window, project, worktree, command)
  local open, machine = terminal_in(shared, worktree.machine, worktree.folder), machine_named(shared, worktree.machine)
  if open then M.go_to(shared, window, open)
  elseif machine then start(shared, window, project, { host = machine.host, cwd = worktree.folder, command = after_setup(worktree.setup, command) }) end
end

function M.pick_worktree(shared, window, terminal)
  ask_about_worktree(shared, window, "pick", terminal, function(answer)
    local label, folder, setup = answer:match("^([^\t]*)\t([^\t]*)\t(.*)$")
    M.open_worktree(shared, window, terminal.project, { machine = label, folder = folder, setup = setup }, nil)
  end)
end

local DELETE = names.text_of(names.FOLDER .. "/worktree-remove.sh")
local DELETES_WITHIN = 600

local function is_in(terminal, machine, folder)
  return terminal.machine == machine and (terminal.folder .. "/"):sub(1, #folder + 1) == folder .. "/"
end

-- What is lost is asked first; what became of it is a notification, as git may take a while. closes_session: the terminals
-- that its session has elsewhere go too.
function M.remove_worktree(shared, window, terminal, closes_session)
  ask_about_worktree(shared, window, "remove", terminal, function(answer)
    local label, folder, lost = answer:match("^([^\t]*)\t([^\t]*)\t(.*)$")
    local name, words = folder:match("[^/]*$"), { "bash", "-c", DELETE, "bash", "delete", folder, lost }
    for _, other in ipairs(shared.terminals) do
      if is_in(other, label, folder) or closes_session and other.session == terminal.session then
        rex.call("block.close", { session_id = other.session, block_id = other.block })
      end
    end
    background.ask(shared.underway, background.on(machine_named(shared, label), words), DELETES_WITHIN, function(problem)
      background.notify(problem == "" and "Worktree deleted" or "Worktree not deleted", problem == "" and name or name .. ": " .. problem)
    end)
  end)
end

local function start_main_chat(shared, window, project, title)
  ask_for_place(shared, window, title, place_in_focus(shared, window), function(host, folder)
    shared.store.main[project] = start(shared, window, project, { host = host, cwd = folder, command = { "claude" } })
  end)
end

-- A project starts as its main chat.
function M.new_project(shared, window)
  popup.ask(shared.popup, window, { "name", "New project", "" }, function(name) start_main_chat(shared, window, name, "New project " .. name) end)
end

function M.new_main_chat(shared, window, project)
  start_main_chat(shared, window, project, "New chat in " .. project)
end

-- Every session of that name; its chats that ended go along.
local function rename_project(shared, old, new)
  if old == new then return end
  for _, session in ipairs(shared.sessions) do
    if session.project == old then rex.session.set_label{ session_id = session.id, label = new } end
  end
  chats.rename_project(shared.store, old, new)
end

function M.ask_new_name(shared, window, project)
  popup.ask(shared.popup, window, { "name", "Rename project", project }, function(name) rename_project(shared, project, name) end)
end

-- Its chats run on in no project; those that ended are let go.
function M.delete_project(shared, project)
  rename_project(shared, project, rows.NO_PROJECT)
  shared.store.main[rows.NO_PROJECT] = nil
end

-- A chat's project is its session's name, so it moves with all its tabs, its programs running on.
function M.move(shared, terminal, project)
  if shared.store.main[terminal.project] == terminal.block then shared.store.main[terminal.project] = nil end
  local _, problem = rex.session.set_label{ session_id = terminal.session, label = project }
  complain(problem, "could not move " .. terminal.title)
end

function M.project_from(shared, window, terminal)
  popup.ask(shared.popup, window, { "name", "New project from this chat", "" }, function(name)
    M.move(shared, terminal, name)
    shared.store.main[name] = terminal.block
  end)
end

function M.pin_or_unpin(shared, block)
  shared.store.pins[block] = not shared.store.pins[block] or nil
end

local STARTING = "starting"

-- What is known of it goes over to its new terminal once Claude runs there (chats.lua). One that ended before its first
-- message has nothing to go on from, so it starts anew.
local function bring_back(shared, window, chat)
  local machine, is_empty = machine_named(shared, chat.machine) or {}, work.is_empty(shared, chat)
  local command = is_empty and { "claude" } or work.command_of(shared, chat)
  local block = start(shared, window, chat.project, { host = machine.host, cwd = chat.folder, command = command })
  if is_empty and block then chats.rename_block(shared.store, chat.block, block) end
  return block
end

-- Also one that is too new to have been read.
local function is_open(block)
  return names.ask(block, "size").columns ~= nil
end

-- It is listed as ended until Claude runs, which takes a while on another machine, or an answer when Claude asks about the
-- folder: another click goes to the terminal it is coming back in.
function M.resume(shared, window, chat)
  local coming_back = shared.coming_back[chat.block]
  local terminal = shared.terminal_named(coming_back)
  if terminal then return M.go_to(shared, window, terminal) end
  if coming_back == STARTING or coming_back and is_open(coming_back) then return end
  shared.coming_back[chat.block] = STARTING
  shared.coming_back[chat.block] = bring_back(shared, window, chat)
end

-- url_of() answers nil without one, which is told only once GitHub was asked anew.
local function open_or_tell(shared, window, terminal, url_of, none)
  if url_of() then return M.open_url(window, url_of()) end
  git.ask_pull_request(shared.git, machine_named(shared, terminal.machine), terminal.folder, function()
    if url_of() then M.open_url(window, url_of()) else background.notify(none, "for " .. terminal.folder) end
  end)
end

function M.open_pull_request(shared, window, terminal)
  open_or_tell(shared, window, terminal, function()
    local _, pull_request = git.of(shared.git, terminal)
    return pull_request and pull_request.url
  end, "No pull request")
end

function M.open_issue(shared, window, terminal)
  open_or_tell(shared, window, terminal, function() return git.issue_of(shared.git, terminal) end, "No Linear issue")
end

function M.open_url(window, url)
  M.ask_app(window, "client.url.open", { url = url })
end

-- pull_requests: { number, title, url } each. The only one at once, else the one picked.
function M.pick_pull_request(shared, window, pull_requests, bounds)
  if #pull_requests == 1 then return M.open_url(window, pull_requests[1].url) end
  local lines = {}
  for i, one in ipairs(pull_requests) do lines[i] = i .. "\t#" .. one.number .. " " .. one.title end
  popup.ask(shared.popup, window, { "menu", table.concat(lines, "\n"), bounds = bounds }, function(answer)
    M.open_url(window, pull_requests[tonumber(answer)].url)
  end)
end

-- Another machine's ports are carried here first, all of them, as a page calls its server on the others. A port
-- carried by an earlier click fails here and works on through that one. ssh leaves by itself after an hour's quiet.
local CARRY = [[
  url=$1 machine=$2; shift 2
  if ssh -f -o BatchMode=yes -o ConnectTimeout=10 -o ControlPath=none "$@" "$machine" sleep 3600 >/dev/null 2>&1
  then open "$url"; else echo failed; fi
  echo .
]]
local CARRIED_WITHIN = 30

-- A server whose page lives elsewhere and calls it on localhost: Drizzle Studio's.
local PAGES = { [4983] = "https://local.drizzle.studio" }

local function open_port(shared, window, terminal, port, servers)
  local url, machine = PAGES[port] or "http://localhost:" .. port, machine_named(shared, terminal.machine)
  if not machine or not machine.ssh then return M.open_url(window, url) end
  local words = { "sh", "-c", CARRY, "sh", url, machine.ssh }
  for _, server in ipairs(servers) do
    words[#words + 1] = "-L"
    words[#words + 1] = server.port .. ":localhost:" .. server.port
  end
  background.ask(shared.underway, words, CARRIED_WITHIN, function(problem)
    if problem ~= "" then background.notify("No ports from " .. machine.label, "ssh could not connect.") end
  end)
end

-- Those of all a chat's tabs.
local function servers_of(shared, terminal)
  return look.servers_of(shared.beside(terminal))
end

function M.open_server(shared, window, terminal, port)
  open_port(shared, window, terminal, port, servers_of(shared, terminal))
end

-- The only one at once, else the one picked.
function M.open_ports(shared, window, terminal, bounds)
  local servers, lines = servers_of(shared, terminal), {}
  if #servers == 1 then return open_port(shared, window, terminal, servers[1].port, servers) end
  for i, server in ipairs(servers) do lines[i] = i .. "\tlocalhost:" .. server.port .. "  " .. server.program end
  popup.ask(shared.popup, window, { "menu", table.concat(lines, "\n"), bounds = bounds(#servers) }, function(answer)
    open_port(shared, window, terminal, servers[tonumber(answer)].port, servers)
  end)
end

-- Every chat, the ones that ended too: "number<TAB>title<TAB>where", as popup.sh shows them.
-- on_pick(terminal): for one that runs.
function M.search(shared, window, on_pick)
  local acts, lines = {}, {}
  local function add(chat, where, act)
    acts[#acts + 1] = act
    lines[#lines + 1] = #acts .. "\t" .. chat.title:gsub("%c", " ") .. "\t" .. chat.project .. " · " .. chat.machine .. where
  end
  for _, terminal in ipairs(shared.terminals) do
    add(terminal, " · " .. look.place((terminal.folder:gsub(" %(deleted%)$", ""))), function() on_pick(terminal) end)
  end
  for _, chat in ipairs(shared.ended) do add(chat, " · ended", function() M.resume(shared, window, chat) end) end
  popup.ask(shared.popup, window, { "go_to", table.concat(lines, "\n") }, function(answer) acts[tonumber(answer)]() end)
end

-- hunk, beside the chat: the branch's work since it left origin's main, committed or not; on a clean main the last commit.
local HUNK = [[
  base=$(git merge-base origin/HEAD HEAD) || base=
  if [ "$base" = "$(git rev-parse HEAD)" ] && [ -z "$(git status --porcelain)" ]; then base=HEAD~1; fi
  exec hunk diff --watch --transparent-bg --agent-notes $base
]]

-- Each is asked: hunk starts from a shell, and what was read may still say that one.
local function hunk_beside(shared, terminal)
  for _, other in ipairs(shared.terminals) do
    local runs = other.window == terminal.window and other.reachable and names.ask(other.block, "process").foreground
    if runs and runs.name == "hunk" then return other end
  end
  return nil
end

-- shown: a block, as a layout names it.
local function open_beside(terminal, shown)
  local made, problem = rex.session.new_split{
    session_id = terminal.session, anchor_id = terminal.block, direction = "horizontal", side = "after", focus = true, layout = { block = shown },
  }
  complain(problem, "could not open " .. shown.flavor .. " beside " .. terminal.title)
  if made then rex.session.disown_block{ session_id = terminal.session, block_ids = made.block_ids } end
end

-- folder: a worktree the chat works in, when it isn't the chat's own.
function M.open_review(shared, window, terminal, folder)
  M.go_to(shared, window, terminal)
  local open = hunk_beside(shared, terminal)
  if open then return M.focus(open) end
  open_beside(terminal, { flavor = names.SHELL, host = terminal.host, options = { cwd = folder or terminal.folder, command = { "sh", "-c", HUNK } } })
end

local function files_beside(shared, terminal)
  for _, window in ipairs(shared.windows) do
    if window.id == terminal.window then return window.files end
  end
  return nil
end

-- Rex's file browser in the chat's folder, as herdr's Files panel.
function M.open_or_close_files(shared, window, terminal)
  local open = files_beside(shared, terminal)
  if open then return rex.call("block.close", { session_id = terminal.session, block_id = open }) end
  M.go_to(shared, window, terminal)
  open_beside(terminal, { flavor = names.FILES, host = terminal.host, options = { working_dir = terminal.folder } })
end

function M.open_or_close_review(shared, window, terminal)
  local open = hunk_beside(shared, terminal)
  if not open then return M.open_review(shared, window, terminal) end
  rex.call("block.close", { session_id = open.session, block_id = open.block })
end

local ANSWER_NOTES = "Answer my review notes in the live Hunk window for this repository. "
  .. "Read them with `hunk session comment list --repo . --type user --json`, then reply in each note's own thread with "
  .. "`hunk session comment apply --repo . --stdin --focus`, one item per note "
  .. '({"replyTo": <its noteId>, "summary": <your answer>, "author": "Claude"}). '
  .. "Keep each answer to one or two plain sentences: no rationale, no quoting the note; change code only where a note asks for it."

-- terminal: the chat, or the review beside it.
function M.answer_notes(shared, terminal)
  for _, other in ipairs(shared.terminals) do
    if other.window == terminal.window and rows.group(other) ~= "shell" then
      return names.ask(other.block, "input", { parts = { { paste = ANSWER_NOTES }, { key = "enter" } } })
    end
  end
  background.notify("No agent in this tab", "Start one to answer the hunk notes")
end

return M
