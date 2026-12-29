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
