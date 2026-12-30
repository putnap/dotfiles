#!/usr/bin/env bash
# What the Rex tree does with chats and projects: its menus, main chats, pins, the inbox, chats ready for review, those
# that ended, reviews and ports, and the keys that act on the chat in focus. The stand-in Claude is in rex-lab.sh.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"

# devbox is reached through ssh here, for all but Rex itself.
patch tree/server.lua 'host.endpoints[1]:match("^ssh://(.+)$")' host.label
cat > "$lab/bin/ssh" <<SSH
#!/bin/sh
if [ "\$1" = -f ]; then echo "ssh \$*" >> "$lab/opened"; exit; fi
for last; do :; done
exec sh -c "\$last"
SSH
chmod +x "$lab/bin/ssh"; touch "$lab/opened"
start_servers

# chat PROJECT SESSION FOLDER: titled "Chat SESSION".
chat() { new_session "$1" --shell none -c "$3" "${@:4}" -- "$lab/bin/claude" --resume "$2"; }
# say SESSION TEXT: typed to its Claude.
say() { here block call write "$(jq -n --arg data "$2"$'\r' '{$data}')" -b "$(block "$1" shell)" >/dev/null; }
# from SESSION COMMAND...: with that session's tree, popup and focus, not those of $connect.
from() { connect=$1 "${@:2}"; }
# press SESSION ACTION...: a key there. Only an app can switch session, so a step's last part fails here.
press() { here do -s "$1" "${@:2}" >/dev/null 2>&1 || true; }
press_well() { here do -s "$1" "${@:2}" >/dev/null || fail "$2 failed"; }
shells() { here block list -s "$1" --json | jq '[.blocks[] | select(.label == "shell")] | length'; }
has_shells() { [ "$(shells "$1")" = "$2" ]; }
# Under a heading, up to the next.
under() { tree | awk -v chevron=$'\xee\xaa\xb4|\xee\xaa\xb6' -v from="$1" -v wanted="$2" 'index($0, wanted) && inside { found = 1 } index($0, from) { inside = 1; next } $0 ~ chevron { inside = 0 } END { exit !found }'; }
not_under() { ! under "$@"; }
inbox_has() { inbox | grep -qF -- "$1"; }
inbox_lacks() { ! inbox_has "$1"; }
menu_of() { until_true shows "$1" || fail "no $1 in the tree"; mouse from="$(line_of "$1")" to="$(line_of "$1")" button=right; }
item_line() { here block capture -b "$(popup)" | grep -nF -- "$1" | head -1 | cut -d: -f1; }
# choose ITEM: a click on it. Again when the menu showed it before it was ready for one.
choose() {
  until_true asks "$1" || fail "the menu has no $1"
  until_true chosen "$1" "$(popup)" || fail "a click on $1 did not close the menu"
}
chosen() {
  here do "$lab/drag.lua" session="$connect" block="$2" from="$(item_line "$1")" to="$(item_line "$1")" column=6 >/dev/null
  sleep 0.3; [ "$(popup)" != "$2" ]
}
end_chat() { here block close "$(block "$1" shell)" >/dev/null; }

connect=$(new_session Connect)
until_true eval 'catalog=$(chat Connect catalog "$lab/pickitoo" --host devbox)' || fail "devbox was not reached"
lead=$(chat Connect lead "$lab/pickitoo")
orders=$(chat Connect orders "$worktree")
seeds=$(chat Garden seeds "$lab")
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 50
until_true under Idle "Chat orders" || fail "the chats are not listed"

# A chat made main is its project's heading.
menu_of "Chat lead"
choose "Make main chat"
until_true hides "Chat lead" || fail "the main chat is still in the list"
here window new -s "$lead" --json >/dev/null
click "$(line_of Connect)"
until_true brought "$lead" "Chat lead" || fail "a click on the project did not go to its main chat"

# A pinned chat stays in the inbox; the same menu opens by key, on the chat in focus.
press_well "$orders" pin
until_true inbox_has "Chat orders" || fail "a pinned chat is not in the inbox"
press_well "$orders" menu
menu_top() { here session inspect "$orders" --json | jq --arg popup "$(from "$orders" popup)" '.windows[].layers[] | select(any(.blocks[]; .block_id == $popup)) | .bounds[1] > 0.05'; }
[ "$(menu_top)" = true ] || fail "the menu opened by key is not beside its chat's row"
from "$orders" choose Unpin
until_true inbox_lacks "Chat orders" || fail "an unpinned chat stayed in the inbox"

# One menu at a time: another takes its place, and it goes when the focus leaves it, or a new plugin starts.
menu_of Connect; until_true asks Rename || fail "no menu of the project"
first_menu=$(popup)
menu_of "Chat orders"; until_true asks "Make main chat" || fail "another menu did not take the first one's place"
[ "$(popup)" != "$first_menu" ] || fail "the first menu is still open"
here focus -s "$connect" "$(block "$connect" shell)" >/dev/null
until_true no_popup || fail "a menu stayed after the focus left it"
menu_of Connect; until_true asks Rename || fail "no menu after one was closed"
here api call server.plugin_restart '{"name":"tree"}' >/dev/null
until_true no_popup || fail "a new plugin left a menu it cannot answer"
until_true shows "Chat orders" || fail "no tree after the plugin started anew"

# One answered at once closes too, its answer taken: Rex keeps a pane whose program ended within half a second.
for i in 1 2 3; do
  menu_of Connect; until_true popup || fail "no menu to answer at once"
  type_in $'\x1b'; until_true no_popup || fail "a menu left at once stayed open"
done

# A chat that stopped working is ready until its check is clicked, or it was looked at for a while and left.
finish_turn() { say "$1" "state working"; until_true under Working "$2" || fail "$2 is not working"; say "$1" "state idle"; until_true under "Ready for review" "$2" || fail "$2 is not ready"; }
finish_turn "$orders" "Chat orders"
inbox_has "Chat orders" || fail "a chat ready for review is not in the inbox"
click_at "$(line_of "Chat orders")" 6
until_true under Idle "Chat orders" || fail "a click on the check did not take the chat for reviewed"
finish_turn "$orders" "Chat orders"
click "$(line_of "Chat orders")"; press "$orders" tree_step by=1; sleep 1
under "Ready for review" "Chat orders" || fail "a glance took a chat for reviewed"
click "$(line_of "Chat orders")"; sleep 3.2; press "$orders" tree_step by=1
until_true under Idle "Chat orders" || fail "a chat looked at and left is still ready"

# The keys walk what waits, and go to what came last.
say "$catalog" "state blocked"; until_true inbox_has "Chat catalog" || fail "a chat that asks is not in the inbox"
sleep 1; say "$seeds" "state blocked"; until_true inbox_has "Chat seeds" || fail "another project's chat is not in the inbox"
for session in "$catalog" "$seeds"; do here window new -s "$session" --json >/dev/null; done
press "$connect" tree_latest_waiting
until_true brought "$seeds" "Chat seeds" || fail "the key did not go to the chat that asked last"
press "$seeds" tree_step_inbox by=1
until_true brought "$catalog" "Chat catalog" || fail "the key did not step to the next chat in the inbox"
here window new -s "$seeds" --json >/dev/null
press "$connect" tree_project by=2
until_true brought "$seeds" "Chat seeds" || fail "the key did not go to the second project"
say "$catalog" "state idle"; say "$seeds" "state idle"
until_true inbox_lacks "Chat seeds" || fail "a chat that no longer asks stayed in the inbox"

# A chat that ended is kept, also by a new plugin, and a click brings it back with its pin.
press_well "$orders" pin
until_true inbox_has "Chat orders" || fail "the chat was not pinned again"
end_chat "$orders"
until_true shows Ended || fail "a chat that ended is not kept"
here api call server.plugin_restart '{"name":"tree"}' >/dev/null
ended_unfolds() { shows "Chat orders" || { click "$(line_of Ended)"; sleep 0.4; shows "Chat orders"; }; }
until_true shows Ended && until_true ended_unfolds || fail "the ended chats are not listed after the plugin started anew"
known=$(ids_in Connect)
click "$(line_of "Chat orders")"
came_back() { orders=$(comm -13 <(echo "$known") <(ids_in Connect)); [ -n "$orders" ]; }
until_true came_back || fail "a click did not bring the chat back"
runs_again() { here block capture -b "$(block "$orders" shell)" | tr -d '\n' | grep -q "started with: --resume ordersin .*eng-7284"; }
until_true runs_again || fail "the chat did not come back in its conversation and folder: $(here block capture -b "$(block "$orders" shell)")"
until_true hides Ended || fail "a chat brought back is still listed as ended"
until_true inbox_has "Chat orders" || fail "a chat brought back lost its pin"
press_well "$orders" pin
end_chat "$lead"
main_ended() { has_card "$(line_of Connect)" mark:ended; }
end_all_of() { local id; for id in $(here block list -s "$1" --json | jq -r '.blocks[] | select(.label == "shell") | .block_id'); do here block close "$id" >/dev/null; done; }
end_all_of "$lead"
until_true main_ended || fail "the project does not show that its main chat ended"
known=$(ids_in Connect)
click "$(line_of Connect)"
lead_back() { lead=$(comm -13 <(echo "$known") <(ids_in Connect)); [ -n "$lead" ]; }
until_true lead_back || fail "a click on the project did not bring its main chat back"
main_runs() { ! main_ended && hides "Chat lead"; }
until_true main_runs || fail "the main chat brought back is not the project's again"

# The review opens beside the chat, from the mark of its changes, and the key closes it.
changed_mark() { tree | grep -F "ENG-7284" | grep -q "●"; }
until_true changed_mark || until_true changed_mark || fail "uncommitted changes are not marked"
click_at "$(line_of "ENG-7284")" "$(column_of "$(line_of "ENG-7284")" "●")"
until_true has_shells "$orders" 2 || fail "a click on the mark did not open the review"
sleep 1; press_well "$orders" answer_notes
got_notes() { here block capture -b "$(block "$orders" shell)" | tr -d '\n' | grep -qF "Answer my review notes"; }
until_true got_notes || fail "the chat was not told to answer the notes"
press_well "$orders" review
until_true has_shells "$orders" 1 || fail "the key did not close the review"

# The keys of the chat in focus.
fork_runs() { here block list -s "$orders" --json | jq -r '.blocks[] | select(.label == "shell") | .block_id' | while read -r id; do here block capture -b "$id"; done | tr -d '\n' | grep -qF -- "--resume orders --fork-session"; }
focus_chat() { here focus -s "$orders" "$(block "$orders" shell)" >/dev/null; }
focus_chat; press_well "$orders" fork_beside
until_true has_shells "$orders" 2 || fail "no fork beside the chat"
until_true fork_runs || fail "the fork does not go on from the chat's conversation"
in_focus() { here session inspect "$1" --json | jq -r '.active_window_id as $w | .windows[] | select(.window_id == $w) | .focused_block_id'; }
before=$(in_focus "$orders"); press_well "$orders" chat_terminal
[ "$(in_focus "$orders")" != "$before" ] || fail "the key did not go to the chat's other terminal"
press_well "$orders" chat_terminal
[ "$(in_focus "$orders")" = "$before" ] || fail "the key did not come back"
press_well "$orders" claude_in_tab
until_true eval '[ "$(tabs "$orders")" = 2 ]' || fail "no Claude in a new tab"

# What floats over a tab is closed alone.
press_well "$orders" artifacts
tool() { block "$orders" tree-tool; }
no_tool() { ! tool; }
until_true tool || fail "the agents' pages did not open"
press_well "$orders" close_tab -b "$(tool)"
until_true no_tool || fail "the key did not close what floats over the tab"
[ "$(tabs "$orders")" = 2 ] || fail "the key closed the tab under it too"

# Another machine's server opens here, all the chat's ports carried along; with several it asks which.
serves() { here window new -s "$catalog" --json --host devbox --shell none -- /usr/bin/env python3 -m http.server --bind 127.0.0.1 "$1" >/dev/null; }
free_port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
first=$(free_port); serves "$first"
globe_line() { tree | grep -A1 -F "Chat catalog" | grep -q $'\xee\xac\x81'; }
until_true globe_line || until_true globe_line || fail "a chat's server is not marked"
open_ports() { local line; line=$(($(line_of "Chat catalog") + 1)); click_at "$line" "$(column_of "$line" $'\xee\xac\x81')"; }
opened() { grep -qF -- "$1" "$lab/opened"; }
open_ports
until_true opened "-L $first:localhost:$first devbox" || fail "the port was not carried here: $(cat "$lab/opened")"
until_true opened "http://localhost:$first" || fail "the page was not opened"
second=$(free_port); serves "$second"; : > "$lab/opened"; sleep 2
open_ports
choose "localhost:$second"
until_true opened "http://localhost:$second" || fail "the port picked was not opened: $(cat "$lab/opened")"

# Projects: a chat moves to another, a chat becomes one, one is renamed with its main chat, one is deleted.
menu_of "Chat catalog"
choose "Move to Garden"
until_true is_in "$catalog" Garden || fail "the menu did not move the chat"
menu_of "Chat orders"
choose "New project from this chat"
until_true asks "Name:" || fail "a new project is not asked for its name"
type_in $'Orders\r'
until_true is_in "$orders" Orders || fail "the chat did not become a project"
menu_of Connect
choose Rename
until_true asks Connect || fail "the name to edit is not there"
type_in $' two\r'
until_true is_in "$lead" "Connect two" || fail "the project was not renamed"
is_in "$connect" "Connect two" || fail "a session kept the old name"
until_true shows "Connect two" || fail "the tree has the old name"
sleep 1; hides "Chat lead" || fail "the renamed project lost its main chat"
menu_of Garden
choose "Delete project"
until_true is_in "$seeds" "No project" || fail "a deleted project's chat is not in no project"
until_true hides Garden || fail "the deleted project stayed"
loose() { tree | sed -n '/No project/,$p' | grep -qF "Chat seeds"; }
until_true loose || fail "the deleted project's chat is not listed"

if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
