#!/usr/bin/env bash
# The list of all of Rex's keys (cmd+/): the tree's, those between panes and Rex's own, each once, and enter does the one picked.
# A stand-in takes the place of the app's picker.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch keys.lua 'rex.ui.pick{' 'pick_for_test{'
patch keys.lua 'local M = {}' "local function pick_for_test(asked)
  local file = io.open(\"$lab/offered\", \"w\")
  for _, item in ipairs(asked.items) do file:write(item.id .. \"\\t\" .. item.detail .. \"\\t\" .. item.title .. \"\\n\") end
  file:close()
  return io.open(\"$lab/picks\"):read(\"*l\")
end
local M = {}"
start_servers
connect=$(new_session Connect --shell none -c "$lab" -- /bin/cat)
until_true block "$connect" tree || fail "no tree"
left=$(block "$connect" shell)
right=$(here split -s "$connect" -b "$left" --split right --json -- /bin/cat | jq -r '.block_id // .block_ids[0]')
focused() { here session inspect "$connect" --json | jq -r '.active_window_id as $w | .windows[] | select(.window_id == $w) | .focused_block_id'; }

here focus -s "$connect" "$right" >/dev/null
echo > "$lab/picks"
here do -s "$connect" all_keys >/dev/null || fail "the list did not open"
offers() { grep -qE "	$1	$2$" "$lab/offered" || fail "$1 is not offered as $2"; }
offers 'cmd\+p' search
offers 'ctrl\+\\ ;' "last pane"
offers 'ctrl\+h' "focus pane left"
offers 'ctrl\+shift\+right' "resize pane right"
offers 'cmd\+f' "find open"
offers 'cmd\+shift\+p' "palette toggle"
offers 'cmd\+3' "tab goto 3"
twice=$(cut -f2 "$lab/offered" | sort | uniq -d)
[ -z "$twice" ] || fail "offered twice: $twice"
grep -E '	ctrl\+h	' "$lab/offered" | cut -f1 > "$lab/picks"
here do -s "$connect" all_keys >/dev/null || fail "the key picked failed"
[ "$(focused)" = "$left" ] || fail "enter on ctrl+h did not go to the pane on the left"
# What is bound is what is listed.
here keymap | grep -E '^ctrl\+h ' >/dev/null || fail "ctrl+h is not bound"
echo ok
