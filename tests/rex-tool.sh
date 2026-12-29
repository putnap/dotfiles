#!/usr/bin/env bash
# lazygit and gh-dash float over a Rex tab: a click beside one closes it, but not while something else runs in it, as an
# editor with work not saved yet.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch init.lua '{ "lazygit" }' "{ \"$lab/bin/lazygit\" }"
patch init.lua '{ "gh-dash" }' "{ \"$lab/bin/editor\" }"
cp "$lab/bin/hunk" "$lab/bin/lazygit"; cp "$lab/bin/hunk" "$lab/bin/editor"
start_servers
tool() { block "$connect" tree-tool >/dev/null; }
no_tool() { ! tool; }
runs() { here block call process -b "$(block "$connect" tree-tool)" | jq -e --arg name "$1" '.foreground.name == $name' >/dev/null; }
# Rex tells the tree of the click only by the focus.
click_beside() { here focus -s "$connect" "$(block "$connect" shell)" >/dev/null; }

connect=$(new_session Connect --shell none -c "$lab" -- /bin/cat)
until_true block "$connect" tree || fail "no tree"
here do -s "$connect" lazygit >/dev/null
until_true runs lazygit || fail "lazygit did not open"
sleep 1; tool || fail "lazygit closed by itself"
click_beside
until_true no_tool || fail "a click beside lazygit did not close it"
here do -s "$connect" github_dashboard >/dev/null
until_true runs editor || fail "the second program did not open"
sleep 1; click_beside
sleep 1.5; tool || fail "a click closed a program that may hold unsaved work"

if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
