-- What Neovim and Rex tell each other: when a key is for Rex's panes and not for Neovim's own splits
-- (rex/.config/rex/panes.lua), and which file was clicked in a chat (rex/.config/rex/tree/clicked.lua).
local M = {}

function M.is_here()
    return vim.env.REX_BLOCK and not vim.env.TMUX
end

-- what: edge, resize or shown. Said through the terminal, as Rex's program status, since a rex command on another
-- machine doesn't reach the Mac's panes. Cleared at once: only the change counts.
function M.tell(what, direction)
    local id = "neovim-" .. what .. "/" .. direction
    vim.api.nvim_ui_send("\27]7501;state=idle:id=" .. id .. "\27\\\27]7501;state=clear:id=neovim-" .. what .. "\27\\")
end

-- Rex knows a Neovim by the process in its terminal, which is this one's parent.
function M.listen()
    local socket = vim.fn.stdpath("state") .. "/rex/" .. vim.uv.os_getppid() .. ".sock"
    vim.fn.mkdir(vim.fs.dirname(socket), "p", tonumber("700", 8))
    -- Left behind by a Neovim that was killed; no other process has this one's parent now.
    os.remove(socket)
    pcall(vim.fn.serverstart, socket)
end

-- What rex-to-nvim wrote (agents/.local/bin/rex-to-nvim): the line and column, then the path to the end of the file.
local function take_request(id)
    local name = vim.fs.dirname(vim.fn.stdpath("state")) .. "/rex-to-nvim/" .. id
    local file = assert(io.open(name))
    local line, column = file:read("*n", "*n")
    file:read("*l")
    local path = file:read("*a")
    file:close()
    os.remove(name)
    return path, line, column
end

-- The file tree and the like keep their window.
local function go_to_a_window_for_files()
    if vim.bo.buftype == "" then
        return
    end
    for _, window in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.bo[vim.api.nvim_win_get_buf(window)].buftype == "" then
            return vim.api.nvim_set_current_win(window)
        end
    end
    vim.cmd.new()
end

-- line: 0 for none. The path is an argument that nothing expands, whatever is in it.
local function open(path, line, column)
    go_to_a_window_for_files()
    vim.cmd.edit({ args = { path }, magic = { file = false, bar = false } })
    if line > 0 then
        vim.api.nvim_win_set_cursor(0, { math.min(line, vim.api.nvim_buf_line_count(0)), math.max(column - 1, 0) })
    end
end

local function open_if_file(id)
    local path, line, column = take_request(id)
    local found = vim.uv.fs_stat(path)
    assert(path:sub(1, 1) == "/" and found and found.type == "file", "not a file")
    open(path, line, column)
end

-- Rex then brings this pane to the front.
function M.open_requested(id)
    open_if_file(id)
    M.tell("shown", "here")
    return ""
end

-- In a Neovim that floats over the tab to glance at the file.
function M.float_requested(id)
    open_if_file(id)
    vim.keymap.set("n", "q", "<cmd>qa<cr>", { buffer = true, desc = "Close" })
end

return M
