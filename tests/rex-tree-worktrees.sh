#!/usr/bin/env bash
# Worktrees by key in Rex: one made from the chat in focus opens as a session of its project, set up; one that is open is
# gone to; and deleting it closes what runs there. Then the keys that step through projects, and quiet keys.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
start_servers
touch "$lab/notified"
press_well() { here do -s "$1" "${@:2}" >/dev/null || fail "$2 failed"; }
# Only an app can switch session, so a step's last part fails here.
press() { here do -s "$1" "${@:2}" >/dev/null 2>&1 || true; }
shell_says() { here block capture -b "$(block "$1" shell)" | grep -qF -- "$2"; }
new_in_connect() { made=$(comm -13 <(echo "$known") <(ids_in Connect)); [ -n "$made" ]; }

echo '{"worktree":{"setup":"echo setting up in $PWD"}}' > "$lab/pickitoo/paseo.json"
connect=$(new_session Connect -c "$lab/pickitoo")
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 50
sleep 0.5; known=$(ids_in Connect)
press_well "$connect" pick_worktree
until_true asks "worktree in pickitoo" || fail "the key does not ask for a worktree"
until_true asks "eng-7284" || fail "the worktree that is there is not offered"
type_in "fresh"; until_true asks " 0/" || fail "a new name matches one that is there"
type_in $'\r'
until_true new_in_connect || fail "no session for the new worktree"
until_true shell_says "$made" "setting up in" || until_true shell_says "$made" "setting up in" || fail "the new worktree is not set up"
fresh=$(git -C "$lab/pickitoo" worktree list --porcelain | sed -n 's/^worktree \(.*fresh\)$/\1/p')
[ -d "$fresh" ] || fail "no worktree was made"

# Open already, it is gone to.
click "$(line_of Shells)"
in_checkout() { shows "· fresh"; }
until_true in_checkout || until_true in_checkout || fail "the tree does not name the worktree's branch"
here window new -s "$made" --json --shell none -- /bin/cat >/dev/null
known=$(ids_in Connect)
press_well "$connect" pick_worktree
until_true asks "fresh" || fail "the new worktree is not offered"
pick "/fresh"
until_true shell_says "$made" "setting up in" || fail "the worktree's session is gone"
sleep 1; [ "$(ids_in Connect)" = "$known" ] || fail "a worktree that is open got a second session"

# Deleting it asks, and any key but enter keeps it.
connect_was=$connect; connect=$made
here focus -s "$made" "$(block "$made" shell)" >/dev/null
press_well "$made" remove_worktree
until_true asks "Delete this worktree?" || fail "deleting does not ask"
asks "$fresh" || fail "it does not say which folder goes"
type_in n; until_true no_popup || fail "another key did not close the question"
[ -d "$fresh" ] || fail "it was deleted without a yes"
press_well "$made" remove_worktree
until_true asks "Delete this worktree?" || fail "deleting does not ask again"
type_in $'\r'
gone() { [ ! -e "$fresh" ]; }
until_true gone || until_true gone || until_true gone || fail "the worktree stayed: $(cat "$lab/notified")"
until_true grep -qF "Worktree deleted" "$lab/notified" || fail "nobody was told"
connect=$connect_was

# Closing a session of a worktree, or its last pane, asks the same; without a yes nothing goes.
session_with_tabs() { made=$(new_session Connect --shell none -c "$worktree" -- /bin/cat); until_true block "$made" tree || fail "no tree"; }
is_gone() { ! here session list --json | jq -e --arg id "$1" '.sessions[] | select(.session_id == $id)' >/dev/null; }
# Until git told the tree about its folder.
until_known() { sleep 3; }
session_with_tabs; until_known
for key in close_pane close_session; do
  connect=$made; press_well "$made" "$key"
  until_true asks "Delete this worktree?" || fail "$key does not ask about the worktree"
  type_in n; until_true no_popup || fail "another key did not close the question of $key"
  [ -d "$worktree" ] || fail "$key deleted the worktree without a yes"
  ! is_gone "$made" || fail "$key closed the session without a yes"
done
here window new -s "$made" --json --shell none -c "$lab/found" -- /bin/cat >/dev/null
here focus -s "$made" "$(block "$made" shell)" >/dev/null; sleep 1
press "$made" close_pane
sleep 1; no_popup || fail "a pane that is not the session's last asks about the worktree"
press_well "$made" close_session
until_true asks "Delete this worktree?" || fail "a session with more tabs does not ask"
until_true asks "enter: delete it" || fail "the question is not ready"
type_in $'\r'
session_and_worktree_gone() { is_gone "$made" && [ ! -e "$worktree" ]; }
until_true session_and_worktree_gone || until_true session_and_worktree_gone || until_true session_and_worktree_gone || fail "the session or its worktree stayed: $(cat "$lab/notified")"
connect=$connect_was
until_known
press_well "$connect" remove_worktree
until_true asks "main checkout" || fail "the main checkout is not refused"
type_in n; until_true no_popup || fail "the refusal did not close"

# Projects, one after the other and round the end; a key with nowhere to go says nothing.
other=$(new_session Garden --shell none -c "$lab" -- /bin/cat); here window new -s "$other" --json >/dev/null
until_true shows Garden || fail "the second project is not listed"
other_in_front() { [ "$(here session inspect "$other" --json | jq -r .active_window_id)" = "$(here session inspect "$other" --json | jq -r '.windows[0].window_id')" ]; }
press "$connect" tree_step_project by=1
until_true other_in_front || fail "the key did not step to the next project"
press_well "$connect" tree_next_waiting
press_well "$connect" tree_project by=9

if grep -q "callback failed\| failed\" error=" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
