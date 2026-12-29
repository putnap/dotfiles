#!/usr/bin/env bash
# What the Rex tree says when there is nothing to do what was asked with: no pull request, no Linear issue, no agent for the
# review's notes, a chat that could not start. And a project with nothing in it asks where its main chat starts.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch tree/actions.lua 'M.ask_app(window, "client.url.open", { url = url })' "rex.exec({ \"$lab/bin/open\", url })"
touch "$lab/opened"
# The other folder gets its pull request only once the tree asked about it.
cat > "$lab/bin/gh" <<GH
#!/bin/sh
[ -e "$lab/has_pull_request" ] || exit 1
printf 'open\t\thttps://github.com/example/example/pull/7\t\t7\tJust made\n'
GH
start_servers
touch "$lab/notified"
press() { here do -s "$connect" "$1" >/dev/null || fail "$1 failed"; }
is_told() { grep -qF -- "$1" "$lab/notified"; }

connect=$(new_session Connect --shell none -c "$lab/pickitoo" -- /bin/cat)
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 44
sleep 2
press pull_request
until_true is_told "No pull request for " || fail "nobody is told that there is no pull request: $(cat "$lab/notified")"
press issue
until_true is_told "No Linear issue for " || fail "nobody is told that there is no issue: $(cat "$lab/notified")"
press answer_notes
until_true is_told "No agent in this tab" || fail "nobody is told that no agent can answer: $(cat "$lab/notified")"
: > "$lab/notified"; touch "$lab/has_pull_request"
press pull_request
until_true grep -qF "pull/7" "$lab/opened" || fail "a pull request made since the last look does not open"
[ ! -s "$lab/notified" ] || fail "it opened, and yet: $(cat "$lab/notified")"

# A project whose last tab closed stays in the tree, with nothing in it.
empty=$(new_session Garden --shell none -- /bin/cat)
until_true shows Garden || fail "the second project is not listed"
until_true block "$empty" tree
here block close "$(block "$empty" shell)" >/dev/null
no_tabs() { [ "$(tabs "$empty")" = 0 ]; }
until_true no_tabs || fail "a tab with nothing but the tree stayed"
sleep 1
click "$(line_of Garden)"
until_true asks "New chat in Garden" || fail "a click on an empty project does not ask where to start a chat"
pick local
until_true asks "$lab/pickitoo" || fail "it does not ask for a folder"
pick pickitoo
is_main() { shows "Garden" && jq -e '.main.Garden' "$lab/state/rex-tree/state.json" >/dev/null; }
until_true is_main || until_true is_main || fail "the chat started is not the project's main chat"

# A machine that went away.
kill "${servers[0]}"; sleep 1
click_at "$(line_of Connect)" "$(column_of "$(line_of Connect)" $'\xee\xa9\xa0')"
until_true asks "New chat in Connect" || fail "+ does not ask where to start a chat"
pick devbox
until_true asks "$lab/found" || fail "it does not ask for a folder there"
pick found
until_true is_told "Could not start in Connect" || fail "nobody is told that the chat did not start: $(cat "$lab/notified"; here block capture -b "$(popup)")"

if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
