#!/usr/bin/env bash
# Keys pressed at once after a pane opened in Rex, before the tree has read it. Here it reads late on purpose, and a review
# takes a moment to become hunk, so that this does not hang on how busy the computer is.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch tree/sidebar.lua 'rex.after(0.1, function()' 'rex.after(2, function()'
patch tree/sidebar.lua 'rex.every(3, refresh)' 'rex.every(20, refresh)'
patch tree/actions.lua "exec $lab/bin/hunk" "sleep 1; exec $lab/bin/hunk"
start_servers
press_well() { here do -s "$1" "${@:2}" >/dev/null || fail "$2 failed"; }
in_focus() { here session inspect "$1" --json | jq -r '.active_window_id as $w | .windows[] | select(.window_id == $w) | .focused_block_id'; }
shells() { here block list -s "$1" --json | jq '[.blocks[] | select(.label == "shell")] | length'; }
has_shells() { [ "$(shells "$1")" = "$2" ]; }
tabs_are() { [ "$(tabs "$connect")" = "$1" ]; }

connect=$(new_session Connect --shell none -c "$worktree" -- "$lab/bin/claude" --resume orders)
until_true block "$connect" tree || until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 44
until_true shows "Chat orders" || until_true shows "Chat orders" || fail "the chat is not listed"

# To the fork that just opened, and back.
chat=$(block "$connect" shell)
here focus -s "$connect" "$chat" >/dev/null
press_well "$connect" fork_beside
fork=$(in_focus "$connect")
[ "$fork" != "$chat" ] || fail "the fork did not get the focus"
press_well "$connect" chat_terminal
[ "$(in_focus "$connect")" = "$chat" ] || fail "the key did not go from a pane that just opened to the chat"
tabs_are 1 || fail "the key opened a tab"
here block close "$fork" >/dev/null
until_true has_shells "$connect" 1 || fail "the fork stayed"

# The review is closed as soon as it shows, not opened twice.
sleep 3
press_well "$connect" review
until_true has_shells "$connect" 2 || fail "no review"
review=$(in_focus "$connect")
runs_hunk() { here block call process -b "$review" | jq -e '.foreground.name == "hunk"' >/dev/null; }
sleep 0.5; press_well "$connect" pin # The tree reads it while it still is a shell.
until_true runs_hunk || fail "the review does not start"
press_well "$connect" review
until_true has_shells "$connect" 1 || fail "the key did not close a review that just opened"

if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
