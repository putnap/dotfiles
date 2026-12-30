#!/usr/bin/env bash
# What stays where it is in the Rex tree when a chat is dropped or gone to: the projects' order, the one that is open, and
# how far the tree is scrolled. Every tab has a tree of its own, so on the way to a chat they must look alike.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
start_servers
start_agents
# A chat's first tab is the one meant below, so every tab must have its tree.
every_tab_has_one() { [ "$(trees "$wolt")$(trees "$uber")$(trees "$trendyol")" = 222 ]; }
until_true every_tab_has_one || fail "not every tab got one tree"

projects() { tree | grep -oE 'Connect|Dotfiles|Garden|No project' | tr '\n' ','; }
in_tree_of() { local connect=$1; "${@:2}"; }
# Without what moves by itself: the dots of a chat that waits, and its minutes; and without the menu of the chat one is in.
drawn() { in_tree_of "$1" screen | perl -CSD -pe 's/[\x{2800}-\x{28ff}]//g; s/<?\d+m//; s/\x{22ef}//; s/\s+$/\n/; s/ +/ /g'; }
look_alike() { [ "$(drawn "$1")" = "$(drawn "$2")" ]; }
differ() { diff <(drawn "$1") <(drawn "$2") || true; }

scroll_down() {
  here do -e 'rex.session.attach_all{ event_scope = "session" } rex.call("block.event", { session_id = "'"$connect"'", block_id = "'"$(block "$connect" tree)"'",
    event = { type = "wheel", payload = { x = 5, y = 11, delta_x = 0, delta_y = 1 } } })' >/dev/null
}

# A drop: the chat's row goes, and nothing else changes place. Here it is the chat the tree is beside.
shown "$(block "$wolt" tree)" 44 50
dotfiles_in_view() { shows "Wolt live orders" && shows Dotfiles; }
until_true in_tree_of "$wolt" dotfiles_in_view || fail "the chat's own tree does not show it"
in_tree_of "$wolt" drag "$(in_tree_of "$wolt" line_of "Wolt live orders")" "$(in_tree_of "$wolt" line_of Dotfiles)"
until_true is_in "$wolt" Dotfiles || fail "the chat did not move"
until_true in_tree_of "$wolt" hides "Wolt live orders" || fail "a drop opened the project it went to"
in_tree_of "$wolt" shows "Uber provider url" || fail "a drop closed the project the chat came from"

# The projects keep their places when the oldest session of the first moves to the second, and when the plugin starts anew.
open_project Connect
[ "$(projects)" = "Connect,Dotfiles,No project," ] || fail "unexpected projects: $(projects)"
drag "$(line_of "local · ")" "$(line_of Dotfiles)"
until_true is_in "$connect" Dotfiles || fail "the shell did not move"
sleep 1
[ "$(projects)" = "Connect,Dotfiles,No project," ] || fail "a drop changed the projects' order: $(projects)"
here api call server.plugin_restart '{"name":"tree"}' >/dev/null
garden=$(new_session Garden --shell none -c "$lab" -- "$lab/agent.sh" idle "Loose seeds")
until_true shows Garden || until_true shows Garden || fail "the plugin did not come back"
[ "$(projects)" = "Connect,Dotfiles,Garden,No project," ] || fail "a restart changed the projects' order: $(projects)"

# A click on a chat: its tree is as far down, in a tab the app has shown and in one it hasn't.
low() { shown "$(block "$1" tree)" 44 26; }
for id in "$connect" "$uber" "$trendyol"; do low "$id"; done
open_project Connect
scroll_down
until_true hides Projects || fail "the tree did not scroll"
sleep 0.5
click "$(line_of "Trendyol catalog")"
until_true look_alike "$connect" "$trendyol" || fail "the tree of the chat gone to is another: $(differ "$connect" "$trendyol")"
# It is drawn for its size at once, not at the next look at what changed.
resized=$(block "$trendyol" tree)
border() { here block capture -b "$resized" | perl -CSD -ne 'print(length $1), exit if /^(\x{2500}+)/'; }
[ "$(border)" = 44 ] || fail "the border is $(border) wide in a tree of 44"
shown "$resized" 60 26; sleep 0.05
[ "$(border)" = 60 ] || fail "a tree of another size is drawn late: its border is $(border) wide"

# One out of view, gone to by key, is scrolled into view.
low "$trendyol"
scroll_down; scroll_down; sleep 0.4
here do tree_next_waiting -s "$trendyol" >/dev/null 2>&1 || true
until_true in_tree_of "$uber" shows "Uber provider url" || fail "a chat gone to is out of view"

# A chat in no project leaves open the project that was.
here do -s "$garden" -e 'rex.session.set_label{ label = "No project" }' >/dev/null
until_true hides Garden || fail "the chat is still in its project"
shown "$(block "$connect" tree)" 44 60; shown "$(block "$garden" tree)" 44 60
open_project Connect
until_true shows "Loose seeds" || fail "the chat in no project is not listed"
click "$(line_of "Loose seeds")"
until_true look_alike "$connect" "$garden" || fail "a chat in no project changed the tree: $(differ "$connect" "$garden")"
in_tree_of "$garden" shows "Uber provider url" || fail "a chat in no project closed the project"

if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
