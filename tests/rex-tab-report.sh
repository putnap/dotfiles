#!/usr/bin/env bash
# rex-tab --report: what a chat started tells that chat, on whichever machine either runs, and nobody else.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
rex_tab=$repo/agents/.local/bin/rex-tab

# A chat that starts a helper, then keeps what is typed to it; "state STATE" changes its own.
cat > "$lab/chat.sh" <<'CHAT'
#!/bin/bash
own=$1; shift
state() { printf '\033]7501;state=%s:app=claude-code\033\\' "$1"; }
state idle
echo "$REX_BLOCK" > "$own.block"
"$@" > "$own.started" 2>&1 </dev/null
while IFS= read -r line; do
  case $line in "state "*) state "${line#state }" ;; *) printf '%s\n' "$line" >> "$own.heard" ;; esac
done
CHAT
# Reports as soon as the test says so.
cat > "$lab/helper.sh" <<'HELPER'
#!/bin/bash
own=$1; shift
echo "$REX_ASKED_BY" > "$own.asked_by"
until [ -e "$own.go" ]; do sleep 0.1; done
"$@" > "$own.said" 2>&1 </dev/null
echo "ended $?" >> "$own.said"
exec sleep 600
HELPER
chmod +x "$lab/chat.sh" "$lab/helper.sh"

report=$'All "fine",\nbrand \033[201~is required'
# chat NAME ON HOST...: a chat with a helper, on another machine unless ON is empty. Prints its session.
chat() {
  local on=(); [ -z "$2" ] || on=(--on "$2")
  new_session Connect --shell none "${@:3}" -- "$lab/chat.sh" "$lab/$1" "$rex_tab" "helper of $1" ${on[@]+"${on[@]}"} --cwd "$lab/found" -- "$lab/helper.sh" "$lab/$1.helper" "$rex_tab" --report "$report"
}
has() { grep -qF -- "$2" "$lab/$1" 2>/dev/null; }
soon() { until_true "$@" || until_true "$@" || until_true "$@"; }
type_to() { here send --submit -s "$1" -b "$(block "$1" shell)" "$2"; }
state_of() { here block call program_status -b "$(block "$1" shell)" -s "$1" | jq -r '[.. | .state? // empty] | first // "none"'; }
is_state() { [ "$(state_of "$1")" = "$2" ]; }

start_servers
connect=$(new_session Connect)
until_true block "$connect" tree || fail "no tree"
until_true eval 'far=$(chat far "" --host devbox)' || fail "devbox was not reached"
near=$(chat near devbox)
busy=$(chat busy "")
gone=$(chat gone "")
for name in far near busy gone; do soon has "$name.started" block: || fail "$name got no helper: $(cat "$lab/$name.started")"; done

[ "$(cat "$lab/near.helper.asked_by")" = "$(cat "$lab/near.block")" ] || fail "a helper elsewhere does not know who asked"
for name in far busy; do
  cmp -s "$lab/$name.helper.asked_by" "$lab/$name.block" || fail "a helper on the machine of $name does not know who asked"
done

type_to "$busy" "state blocked"; type_to "$gone" "state clear"
until_true is_state "$busy" blocked || fail "the busy chat asks nothing: $(state_of "$busy")"
until_true is_state "$gone" none || fail "the chat that ended still has a state: $(state_of "$gone")"
touch "$lab"/{near,far,busy,gone}.helper.go

for name in near far; do
  soon has "$name.heard" "brand [201~is required" || fail "$name did not hear its helper: $(cat "$lab/$name.helper.said")"
  has "$name.heard" ', which you asked for:' || fail "the report to $name does not say what it is"
  has "$name.heard" 'All "fine",' || fail "the report to $name is not whole"
  soon has "$name.helper.said" "ended 0" || fail "the helper of $name does not know that it was heard"
  [ "$(grep -c required "$lab/$name.heard")" = 1 ] || fail "$name heard it more than once"
done

# Typed now it would answer the question.
soon has busy.helper.said "ended 0" || fail "a report to a chat that asks something is refused: $(cat "$lab/busy.helper.said")"
[ ! -e "$lab/busy.heard" ] || fail "a report was typed into a question"
type_to "$busy" "state working"
soon has busy.heard "is required" || fail "the report did not come after the question"

# A shell that Claude left behind would run it.
soon has gone.helper.said "has ended" || fail "a helper is not told that its chat ended: $(cat "$lab/gone.helper.said")"
has gone.helper.said "ended 1" || fail "a report to nobody is no failure"
[ ! -e "$lab/gone.heard" ] || fail "a report was typed into a shell"

new_session Connect --shell none -- "$lab/helper.sh" "$lab/stray" "$rex_tab" --report "nobody asked" >/dev/null
touch "$lab/stray.go"
soon has stray.said "ended 1" || fail "a session nobody asked for reported"
has stray.said "no chat asked for this session" || fail "it is not told why: $(cat "$lab/stray.said")"
! grep -rqF "nobody asked" "$lab"/*.heard || fail "its report reached a chat"
# A chat brought back has a new block (chats.lua): its helpers, and what waits for it, follow.
cat > "$lab/brought-back.lua" <<'LUA'
package.path = rex.args.config .. "/?.lua;" .. package.path
local reports = require("tree.reports")
local store = { askers = {}, reports = { { to = "old", text = "" } } }
reports.remember(store, "helper", "old")
reports.remember(store, "old", "lead")
reports.rename_block(store, "old", "new")
return { store.askers.helper, store.askers.new, store.reports[1].to, tostring(store.askers.old) }
LUA
renamed=$(here do "$lab/brought-back.lua" config="$lab/config" --json | jq -c .)
[ "$renamed" = '["new","lead","new","nil"]' ] || fail "a chat brought back loses its helpers: $renamed"
echo ok
