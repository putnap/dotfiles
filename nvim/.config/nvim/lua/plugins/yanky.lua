return {
  "gbprod/yanky.nvim",
  opts = {
    system_clipboard = {
      -- Off the Mac the clipboard is the terminal's (OSC 52), and yanky's read of it on every focus
      -- change waits 10 seconds for an answer herdr never sends. LazyVim only turns it off under ssh.
      sync_with_ring = vim.fn.has("mac") == 1,
    },
  },
}
