-- Replaces aserowy/tmux.nvim. The tmux side is the TPM plugin in tmux.conf; herdr-app's side
-- is its keys mod, which talks to the socket below.

local function in_herdr_app()
    return vim.env.HC_TERMINAL_ID and not vim.env.TMUX
end

-- A killed nvim leaves its socket file behind, and serverstart refuses to replace it.
local function is_listening(socket)
    local ok, channel = pcall(vim.fn.sockconnect, "pipe", socket)
    if ok and channel > 0 then
        vim.fn.chanclose(channel)
        return true
    end
    return false
end

-- herdr-app's keys mod asks here about this Neovim's windows and sends its resize keys
-- (herdr-app/.config/herdr-app/mods/keys); ctrl+hjkl arrive as typed keys.
local function listen_for_herdr_app()
    local socket = vim.fn.stdpath("state") .. "/hc/" .. vim.env.HC_TERMINAL_ID .. ".sock"
    vim.fn.mkdir(vim.fs.dirname(socket), "p")
    if vim.uv.fs_stat(socket) and not is_listening(socket) then
        os.remove(socket)
    end
    -- Fails when an outer nvim in this same terminal already listens; it keeps the socket.
    pcall(vim.fn.serverstart, socket)
end

return {
    "mrjones2014/smart-splits.nvim",
    -- v3 moved tmux/herdr support into separate backend plugins; keep v2 until they mature.
    tag = "v2.1.1-final",
    -- Not lazy: the tmux integration needs @pane-is-vim set as soon as nvim starts.
    lazy = false,
    init = function()
        if in_herdr_app() then
            listen_for_herdr_app()
        end
        if require("config.rex").is_here() then
            require("config.rex").listen()
        end
    end,
    opts = {
        -- Matches the old tmux.nvim resize_step_x/y.
        default_amount = 5,
        -- Matches tmux.nvim's cycle_navigation = false.
        -- Neither herdr-app nor Rex has a smart-splits backend, so at an edge their window moves the pane
        -- (herdr-app/.config/herdr-app/mods/keys and rex/.config/rex/panes.lua forward ctrl+hjkl here).
        at_edge = function(ctx)
            local rex = require("config.rex")
            if rex.is_here() then
                rex.tell("edge", ctx.direction)
            elseif in_herdr_app() then
                vim.system({ "herdr-app", "do", "pane.go", "--direction", ctx.direction })
            end
        end,
        ignored_filetypes = { "NvimTree", "neo-tree" },
        float_win_behavior = "previous",
    },
}
