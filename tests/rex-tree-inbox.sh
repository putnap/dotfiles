#!/usr/bin/env bash
# The inbox below the Rex tree: five cards at most, the wheel brings the others, and what a card says of the time.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
# A minute here is a second.
patch tree/look.lua 'if seconds < 60 then' 'seconds = seconds * 60; if seconds < 60 then'
start_servers
connect=$(new_session Connect --shell none -c "$lab" -- /bin/cat)
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 60
for n in 1 2 3 4 5 6 7; do new_session Connect --shell none -c "$lab" -- "$lab/agent.sh" "done" "Chat number $n" >/dev/null; done
cards() { inbox | grep -oE "Chat number [0-9]" | sort | tr '\n' ' '; }
count_is() { [ "$(cards | wc -w)" -eq "$(($1 * 3))" ] && inbox | head -1 | grep -qF "$2"; }
until_true count_is 5 7 || until_true count_is 5 7 || fail "the inbox does not show five cards of seven: $(cards)"
# wheel DELTA LINE: down for a positive one.
wheel() {
  here do -e 'rex.session.attach_all{ event_scope = "session" } rex.call("block.event", { session_id = "'"$connect"'", block_id = "'"$(block "$connect" tree)"'",
    event = { type = "wheel", payload = { x = 5, y = '"$(($2 - 1))"', delta_x = 0, delta_y = '"$1"' } } })' >/dev/null
}
at_inbox() { screen | grep -nE '^ *Inbox ' | cut -d: -f1; }
first=$(cards)
are() { [ "$(cards)" = "$1" ]; }
has_moved() { ! are "$first"; }
wheel 1 "$(($(at_inbox) + 6))"
until_true has_moved || fail "the wheel over the inbox does not bring the cards below"
[ "$(cards | wc -w)" -eq 15 ] || fail "another number of cards after the wheel: $(cards)"
for _ in 1 2 3 4; do wheel 1 "$(($(at_inbox) + 6))"; done
sleep 0.6; last=$(cards)
[ "$(cards | wc -w)" -eq 15 ] || fail "the wheel went past the last card: $(cards)"
wheel -1 "$(($(at_inbox) + 6))"
until_true eval '! are "$last"' || fail "the wheel does not go back at once from the end"
for _ in 1 2 3; do wheel -1 "$(($(at_inbox) + 6))"; done
until_true are "$first" || fail "the wheel does not bring the first cards back"
wheel 1 4; sleep 0.6
are "$first" || fail "the wheel over the chats moved the inbox"

# A pinned chat says how long it has worked, then since when it is idle; one that waits for you says no time.
pinned=$(new_session Connect --shell none -c "$lab" -- "$lab/bin/claude" --resume pinned)
until_true block "$pinned" tree || fail "no tree"
tell() { here block call write "$(jq -n --arg data "$1"$'\r' '{$data}')" -b "$(block "$pinned" shell)" >/dev/null; }
until_true shows "Chat pinned" || fail "the chat is not listed"
card() { inbox | grep -F "Chat pinned"; }
here do -s "$pinned" pin >/dev/null
tell "state working"
works() { card | grep -qE '⠤ [0-9]+m'; }
until_true works || fail "a working chat's card does not say how long: $(card)"
tell "state idle"
# It is ready for review first, until its check is clicked.
is_ready() { tree | grep -A3 -F "Ready for review" >/dev/null && ! card | grep -qE '[0-9]+m'; }
until_true is_ready || fail "a chat that stopped is not ready for review"
sleep 0.6; click_at "$(line_of "Chat pinned")" 7
rests() { card | grep -qE '[0-9]+m' && ! card | grep -q '⠤'; }
until_true rests || fail "an idle chat's card does not say since when: $(card)"
! inbox | grep -F "Chat number" | grep -qE '[0-9]+m' || fail "a chat that waits for you says a time"

if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
