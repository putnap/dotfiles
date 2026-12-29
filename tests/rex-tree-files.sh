#!/usr/bin/env bash
# Files beside a chat in Rex, as herdr's Files panel: Rex's own file browser in the chat's folder and on its machine, by an
# action or the chat's menu, and closed by the same. The keys of the chat go on while the browser has the focus.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
start_servers
touch "$lab/found/a-file-here" "$lab/pickitoo/a-file-on-devbox"
press_well() { here do -s "$1" "${@:2}" >/dev/null || fail "$2 failed"; }
files_in() { here block list -s "$1" --json | jq -er 'first(.blocks[] | select(.flavor == "com.superlogical.fs.browser") | .block_id)'; }
no_files_in() { ! files_in "$1"; }
# It draws nothing before an app has told it its size.
lists() { shown "$(files_in "$1")" 60 20; here block capture -b "$(files_in "$1")" | grep -F -- "$2"; }
has_focus() { [ "$(here session inspect "$1" --json | jq -r '.active_window_id as $w | .windows[] | select(.window_id == $w) | .focused_block_id')" = "$2" ]; }

connect=$(new_session Connect --shell none -c "$lab/found" -- "$lab/agent.sh" idle "Chat orders")
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 44
open_project Connect
until_true shows "Chat orders" || fail "the chat is not listed"

press_well "$connect" files
until_true files_in "$connect" || fail "the action opens no files"
until_true lists "$connect" "a-file-here" || fail "they are not those of the chat's folder"
until_true has_focus "$connect" "$(files_in "$connect")" || fail "the files do not have the focus"
sleep 1; tree | grep -qF "Chat orders" || fail "the chat went from the tree"
# The browser is no terminal, so the keys ask about the chat beside it.
press_well "$connect" menu
until_true popup || fail "a key does nothing while the files have the focus"
type_in $'\x1b'; until_true no_popup || fail "the menu stayed"
here focus -s "$connect" "$(files_in "$connect")" >/dev/null; sleep 0.5
press_well "$connect" files
until_true no_files_in "$connect" || fail "the action does not close the files again"
until_true has_focus "$connect" "$(block "$connect" shell)" || fail "the chat did not get the focus back"

# Of a chat on another machine, by its menu.
until_true eval 'far=$(new_session Connect --shell none -c "$lab/pickitoo" --host devbox -- "$lab/agent.sh" idle "Chat far")' || fail "devbox was not reached"
until_true shows "Chat far" || fail "the chat on devbox is not listed"
mouse from="$(line_of "Chat far")" to="$(line_of "Chat far")" button=right
until_true asks "Files" || fail "the menu does not offer the files"
asks "Changes" || fail "the menu does not offer the changes"
item=$(here block capture -b "$(popup)" | grep -oE "Pin|Make main chat|Move to .*|New project from.*|Take out of .*|Files|Changes" | grep -n "^Files" | cut -d: -f1)
for _ in $(seq 2 "$item"); do type_in j; done
type_in $'\r'
until_true lists "$far" "a-file-on-devbox" || fail "the files of a chat on another machine are not its own"

if grep -q "callback failed\| failed\" error=" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
