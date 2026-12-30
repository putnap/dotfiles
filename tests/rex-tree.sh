#!/usr/bin/env bash
# The Rex tree: what it draws of the chats, what clicks and drags on it do, and the keys that walk it. Stand-in
# agents report their state as Claude does (OSC 7501); what the tree shows is read back from the server.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"

start_servers
start_agents

# Every tab gets a tree, whoever opened it.
every_tab_has_one() { [ "$(trees "$connect")" = 1 ] && [ "$(trees "$wolt")" = 2 ] && [ "$(trees "$sidebar")" = 2 ]; }
until_true every_tab_has_one || fail "not every tab got one tree"

order() { tree | grep -oE 'Connect|Dotfiles|Needs input|Working|Ready for review|Idle|Shells' | tr '\n' ','; }
in_order() { [ "$(order)" = "Connect,Needs input,Working,Ready for review,Shells,Dotfiles," ]; }
until_true in_order || fail "wrong order, or a project open beside the one you are in: $(order)"
shows "Uber provider url" || fail "the remote chat has no title"
shows "devbox · pickitoo" || fail "the remote chat does not say where it runs"
shows "needs approval: git push" || fail "a waiting chat does not say what for"
until_true shows "local · pickitoo · ENG-7284" || until_true shows "local · pickitoo · ENG-7284" || fail "a worktree does not say its repository and ticket"
wolt_place() { tree | grep -F "ENG-7284"; }
marked() { wolt_place | grep -q $'\xee\xa9\xa4.*●'; }
until_true marked || until_true marked || fail "no pull request and uncommitted changes marked: $(wolt_place)"
if tree | grep -q '✳'; then fail "Claude's own mark is still in a title"; fi

[ -n "${SHOW:-}" ] && screen

# A click goes to the chat, even in another project; one on a heading folds it.
click "$(line_of "Trendyol catalog")"
until_true brought "$trendyol" "Trendyol catalog" || fail "a click did not bring the chat forward: $(in_front "$trendyol")"
# The first click on a tree out of focus, which Rex keeps to itself: the pointer was heard of on its way there.
in_focus() { here session inspect "$1" --json | jq -r '.active_window_id as $w | .windows[] | select(.window_id == $w) | .focused_block_id'; }
chat_has_focus() { [ "$(in_focus "$connect")" = "$(block "$connect" shell)" ]; }
leave() { here do -s "$connect" -e 'rex.session.focus_block{ block_id = "'"$(block "$connect" shell)"'" }' >/dev/null; chat_has_focus || fail "the shell did not get the focus"; }
open_project Dotfiles
hides "Trendyol catalog" || fail "opening a project did not close the one open before"
leave; mouse_at 4 1 0.1
mouse from="$(line_of "Rex sidebar")" unfocused=heard
until_true brought "$sidebar" "Rex sidebar" || fail "a click did not bring the other project's chat forward"
# One from another app, whose pointer only macOS knows of.
open_project Connect
leave; sleep 1.2; mouse_at 4 "$(line_of "Uber provider url")" 0.1
mouse unfocused=unheard
until_true brought "$uber" "Uber provider url" || fail "a click from another app did not bring the chat forward"
# A focus that came of no click, or of one beside the tree, goes back to the chat and does nothing.
no_click() { sleep 1; leave; mouse_at "$1" "$(line_of Working)" "$2"; mouse unfocused=unheard; until_true chat_has_focus || fail "the tree kept the focus $3"; shows "Wolt live orders" || fail "a focus $3 counted as a click"; }
no_click 4 5 "without a click"
no_click 44 0.1 "from beside it"
# A heading folds, and the focus goes back once the mouse leaves the tree or rests.
click "$(line_of Working)"
until_true hides "Wolt live orders" || fail "a click on a heading did not fold it"
leave; sleep 1; mouse_at 4 "$(line_of Working)" 0.1; mouse unfocused=unheard
until_true shows "Wolt live orders" || fail "a second click did not unfold it"
chat_has_focus && fail "the tree did not keep the focus while the mouse is on it"
mouse moves=true from=5 column=43
until_true chat_has_focus || fail "the tree kept the focus once the mouse left it"
sleep 1; mouse_at 4 "$(line_of Working)" 0.1; mouse unfocused=unheard; until_true hides "Wolt live orders"; sleep 3.4
chat_has_focus || fail "the tree kept the focus with the mouse at rest"
click "$(line_of Working)"; until_true shows "Wolt live orders" || fail "the heading did not unfold again"

# A click that leads to another session: the app then gives its tree the focus, which is no other click.
open_project Dotfiles
leave; mouse_at 4 5 0.2
mouse from="$(line_of "Rex sidebar")" \
  arrives_in="$sidebar" arrives_at="$(here session inspect "$sidebar" --json | jq -r 'first(.windows[].layers[0].blocks[] | select(.label == "tree") | .block_id)')"
sleep 1.5
brought "$sidebar" "Rex sidebar" || fail "the tree of the session a click led to kept the focus"
open_project Connect

# + in a project asks for a machine, then a folder there, and starts Claude in it. The pane it asks in is no terminal
# of the project, and esc closes it.
plus_of() { click_at "$(line_of "$1")" "$2"; }
plus_of Dotfiles 40
until_true asks "New chat in Dotfiles · machine>" || fail "+ does not ask for a machine"
type_in $'\e'
until_true no_popup || fail "esc did not close the question"
chat_has_focus || fail "the closed question did not give the focus back"
[ "$(sessions_in Dotfiles)" = 2 ] || fail "a closed question started something"
plus_of Dotfiles 40
until_true asks "machine>" || fail "+ does not ask a second time"
pick devbox
until_true asks "$lab/pickitoo" || fail "the folder a chat is in on that machine is not offered"
until_true asks "$lab/found" || fail "a repository found on that machine is not offered"
known=$(ids_in Dotfiles)
pick found
dotfiles_got_one() { [ "$(sessions_in Dotfiles)" = 3 ]; }
until_true dotfiles_got_one || fail "picking a folder started no chat"
started=$(comm -13 <(echo "$known") <(ids_in Dotfiles))
in_found() { here block capture -b "$(block "$started" shell)" | tr -d '\n' | grep -qF "started with: in $lab/found"; }
until_true in_found || fail "the chat does not run Claude in the folder picked: $(here block capture -b "$(block "$started" shell)")"
[ "$(here block list -s "$started" --json | jq -r '.blocks[] | select(.label == "shell") | .host // "local"')" != local ] || fail "the chat does not run on the machine picked"
here session kill "$started" >/dev/null
# + beside Projects asks for a name, then where its main chat starts.
plus_of Projects 43
until_true asks "New project" || fail "+ beside Projects does not ask for a name"
type_in $'Fresh one\r'
until_true asks "New project Fresh one · machine>" || fail "a new project does not ask for a machine"
pick local
until_true asks "$lab/pickitoo" || fail "a new project does not ask for a folder"
pick found
until_true shows "Fresh one" || fail "the new project is not in the tree"
here session kill "$(ids_in "Fresh one")" >/dev/null
until_true hides "Fresh one" || fail "a project whose session is gone stayed"

# A chat dragged onto another project moves there with its tabs; let go in its own project, it stays.
drag "$(line_of "Wolt live orders")" "$(line_of "Trendyol catalog")"; sleep 1
is_in "$wolt" Connect || fail "a chat let go in its own project left it"
drag "$(line_of "Wolt live orders")" "$(line_of "Dotfiles")"
until_true is_in "$wolt" Dotfiles || fail "a chat dragged onto another project did not move"
below_dotfiles() { [ "$(line_of "$1")" -gt "$(line_of Dotfiles)" ]; }
open_project Dotfiles
until_true below_dotfiles "Wolt live orders" || fail "the tree does not list the moved chat under its new project"
drag "$(line_of "Wolt live orders")" "$(line_of "Connect")"
until_true is_in "$wolt" Connect || fail "the chat did not move back"
open_project Connect
moved_back() { [ "$(line_of "Wolt live orders")" -lt "$(line_of Dotfiles)" ]; }
until_true moved_back || fail "the tree does not list the chat under its old project again"
[ "$(tabs "$wolt")" = 2 ] || fail "the chat lost a tab on the way"
# From a tree out of focus Rex tells nothing of the drag, so macOS does: the project under the mouse is lit until it is let go.
# drag_unheard TEXT COLUMN LINE
drag_unheard() { leave; sleep 1.2; mouse_at 4 "$(line_of "$1")" 0.1; drags_to "$2" "$3"; mouse unfocused=unheard; }
drag_unheard "Wolt live orders" 6 "$(line_of Dotfiles)"
until_true has_card "$(line_of Dotfiles)" selected || fail "the project a chat is dragged over is not lit"
is_in "$wolt" Connect || fail "a chat moved before it was let go"
# Its name goes along, a line below the mouse, on a card of its own.
below_mouse=$(($(line_of Dotfiles) + 1))
carries() { screen | sed -n "${below_mouse}p" | grep -qF "Wolt live orders" && has_card "$below_mouse" label; }
until_true carries || fail "the name of the dragged chat is not beside the mouse"
let_go
until_true eval '! has_card "$below_mouse" label' || fail "the name of the dragged chat stayed once it was let go"
until_true is_in "$wolt" Dotfiles || fail "a chat dragged from a tree out of focus did not move"
until_true chat_has_focus || fail "the tree kept the focus after a drag"
open_project Dotfiles
drag "$(line_of "Wolt live orders")" "$(line_of "Connect")"
until_true is_in "$wolt" Connect || fail "the chat did not move back once more"
open_project Connect
until_true shows "Wolt live orders" || fail "the tree lost the chat"
drag_unheard "Wolt live orders" 60 "$(line_of Dotfiles)"; sleep 0.5
! has_card "$(($(line_of Dotfiles) + 1))" label || fail "the name of the dragged chat shows with the mouse beside the tree"
let_go
until_true chat_has_focus || fail "the tree kept the focus after a drag out of it"
sleep 0.5; is_in "$wolt" Connect || fail "a chat let go beside the tree moved"
# One on another machine too: Rex ends a remote program whose tab is handed to another session.
runs_on_devbox() { devbox block capture -b "$1" >/dev/null 2>&1; }
remote=$(for id in $(devbox session list --json | jq -r '.sessions[].session_id'); do devbox block list -s "$id" --json | jq -r '.blocks[].block_id'; done | sort | tr '\n' ' ')
drag "$(line_of "Trendyol catalog")" "$(line_of "Dotfiles")"
until_true is_in "$trendyol" Dotfiles || fail "a chat on another machine did not move"
open_project Dotfiles
until_true below_dotfiles "Trendyol catalog" || fail "the tree does not list the remote chat under its new project"
drag "$(line_of "Trendyol catalog")" "$(line_of "Connect")"
until_true is_in "$trendyol" Connect || fail "a chat on another machine did not move back"
open_project Connect
for id in $remote; do runs_on_devbox "$id" || fail "moving a chat ended a program on its machine"; done

# The tree listens to the chats; asking each of them every second took longer than the second.
asked() { grep 'netapi_method=block.method' "$lab/here.log" | grep plugin=tree | grep -c "$(block "$1" shell)" || true; }
before=$(asked "$uber"); sleep 4
[ "$(asked "$uber")" = "$before" ] || fail "the tree asks a quiet chat on another machine again and again"
if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi

# The step keys walk the chats as drawn, from the one in focus. Only an app can switch session, so the action's
# last step fails here; it has brought the chat forward in its own session by then.
step_from() { here do tree_step by="$2" -s "$1" >/dev/null 2>&1 || true; }
step_from "$trendyol" -1
brought "$wolt" "Wolt live orders" || fail "stepping back brought forward: $(in_front "$wolt")"
step_from "$wolt" -1
brought "$uber" "Uber provider url" || fail "stepping back again brought forward: $(in_front "$uber")"

# Past the shells, listed or not, and from one too.
shows "Shells" || fail "no shells to step past"
click "$(line_of Shells)"; sleep 0.6
here window new -s "$trendyol" --json >/dev/null; sleep 0.6
step_from "$uber" -1
until_true brought "$trendyol" "Trendyol catalog" || fail "stepping back from the first chat did not go round to the last one"
here window new -s "$uber" --json >/dev/null; sleep 0.6
step_from "$connect" 1
until_true brought "$uber" "Uber provider url" || fail "stepping on from a shell did not go to a chat"
click "$(line_of Shells)"; sleep 0.6

# One key goes to the chat that waits, also from another project.
here do tree_next_waiting -s "$wolt" >/dev/null 2>&1 || true
until_true brought "$uber" "Uber provider url" || fail "the key did not bring the waiting chat forward"
here window new -s "$uber" --json >/dev/null

# Rex drops a "done" once it was seen; a chat that reports nothing is still a chat.
quiet=$(agent Dotfiles unreported "Seen and quiet" "$lab")
open_project Dotfiles
quiet_is_idle() { tree | grep -A5 -F "Idle" | grep -qF "Seen and quiet"; }
until_true quiet_is_idle || fail "a chat without a status is not listed as idle"
here session kill "$quiet" >/dev/null 2>&1 || here kill "$quiet" >/dev/null

echo ok
