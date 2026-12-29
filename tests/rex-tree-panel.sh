#!/usr/bin/env bash
# The project panel of the Rex tree: beside a project's main chat alone, what the project's chats last said, their pull
# requests, changes and servers, wherever they work; and the key that puts it away.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch tree/actions.lua 'M.ask_app(window, "client.url.open", { url = url })' "rex.exec({ \"$lab/bin/open\", url })"
patch tree/git.lua 'pull_requests = { seconds = 180' 'pull_requests = { seconds = 3'
touch "$lab/opened"

# transcript SESSION LINE...
transcript() { mkdir -p "$lab/claude/projects/-work"; printf '%s\n' "${@:2}" > "$lab/claude/projects/-work/$1.jsonl"; }
said() { jq -nc --arg text "$1" '{ type: "assistant", message: { content: [{ type: "text", text: $text }] } }'; }
# The main chat was started elsewhere and works in the worktree; the other one made a pull request that landed since.
transcript lead "$(jq -nc --arg command "cd $worktree && make" '{ type: "assistant", message: { content: [{ type: "tool_use", input: { command: $command } }] } }')"
transcript orders '{"type":"last-prompt","lastPrompt":"Make the orders live"}' "$(said 'The **orders** are live now, look at them.')" \
  '{"type":"pr-link","prUrl":"https://github.com/example/example/pull/5"}'

start_servers
chat() { new_session "$1" --shell none -c "$3" -- "$lab/bin/claude" --resume "$2"; }
lead=$(chat Connect lead "$lab")
orders=$(chat Connect orders "$lab/pickitoo")
connect=$lead
until_true block "$lead" tree || fail "no tree"
# As the app does, which tells how wide the tab is.
fit_tab() { shown "$(block "$lead" tree)" 44 50; shown "$(block "$lead" shell)" 200 50; }
fit_tab
menu_of() { until_true shows "$1" || fail "no $1 in the tree"; mouse from="$(line_of "$1")" to="$(line_of "$1")" button=right; }
panel() { block "$lead" tree-panel; }
no_panel() { ! panel; }
panel_screen() { here block capture -b "$(panel)"; }
tells() { panel_screen | grep -qF -- "$1"; }
panel_line() { panel_screen | grep -nF -- "$1" | head -1 | cut -d: -f1; }
click_panel() { here do "$lab/drag.lua" session="$lead" block="$(panel)" from="$(panel_line "$1")" to="$(panel_line "$1")" column="${2:-6}" >/dev/null; }
failed() { echo "--- panel"; panel_screen || true; fail "$1"; }

# Only a main chat has one.
sleep 1; no_panel || fail "a chat that is not main has a panel"
menu_of "Chat lead"; until_true asks "Make main chat" || fail "no menu"
type_in "$(here block capture -b "$(popup)" | grep -nF "Make main chat" >/dev/null && printf j)"$'\r'
until_true panel || { fit_tab; until_true panel; } || fail "the main chat has no panel"
[ "$(here block list -s "$orders" --json | jq '[.blocks[] | select(.label == "tree-panel")] | length')" = 0 ] || fail "another chat has a panel"
shown "$(panel)" 52 50
until_true tells "Chat orders" || failed "the project's chat is not told"
until_true tells "The orders are live now" || failed "what the chat last said is not told"
until_true tells "#1 Live orders" || failed "the pull request of a worktree the main chat works in is not told"
tells "Merged and closed" || failed "a pull request that landed is not told"
# A chat Claude did not name yet goes by what it was asked.
here block call write "$(jq -n --arg data $'title Claude Code\r' '{$data}')" -b "$(block "$orders" shell)" >/dev/null
until_true tells "Make the orders live" || failed "a chat without a name does not go by what it was asked"
here block call write "$(jq -n --arg data $'title Chat orders\r' '{$data}')" -b "$(block "$orders" shell)" >/dev/null
until_true tells "Chat orders" || failed "a chat did not get its name"
click_panel "Merged and closed"
until_true tells "#5 Earlier work" || failed "a click did not list those that landed"
until_true tells "eng-7284" || failed "the changes in the worktree are not told"
panel_screen | grep -F eng-7284 | grep -qF "+1" || failed "the lines changed are not told"
# Amber while its checks run, green else.
color_of() { here block capture -b "$(panel)" --format vt | grep -aF "#1" | grep -aF "Live orders" | grep -aoE '38[;:]2[;:]+[0-9]+[;:][0-9]+[;:][0-9]+' | tr ':' ';' | sed 's/;;/;/' | grep -v '69;71;90' | head -1; }
[ "$(color_of)" = "38;2;166;227;161" ] || failed "an open pull request is not green but $(color_of)"
sed -i.bak 's#open\\t\\t#open\\trunning\\t#' "$lab/bin/gh"
grep -q running "$lab/bin/gh" || fail "the stand-in for gh has no running checks"
until_amber() { [ "$(color_of)" = "38;2;250;179;135" ]; }
until_true until_amber || until_true until_amber || until_true until_amber || failed "one whose checks run is not amber but $(color_of)"
click_panel "#1 Live orders"
until_true grep -qF "pull/1" "$lab/opened" || failed "a click did not open the pull request"

# A click on a chat goes there, one on changes opens their review beside the chat.
here window new -s "$orders" --json >/dev/null
click_panel "Chat orders"
until_true brought "$orders" "Chat orders" || failed "a click on the chat did not go there"
click_panel "eng-7284"
reviews() { [ "$(here block list -s "$lead" --json | jq '[.blocks[] | select(.label == "shell")] | length')" = 2 ]; }
until_true reviews || failed "a click on the changes did not open their review"

# ctrl+l never goes into it, and its tab's last terminal takes it along.
sleep 1; here do -s "$lead" show_or_hide_panel >/dev/null || fail "no key for the panel"
until_true no_panel || fail "the key did not put the panel away"
here do -s "$lead" show_or_hide_panel >/dev/null
fit_tab; until_true panel || fail "the key did not bring the panel back"

if grep -q "callback failed\| failed\" error=" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
