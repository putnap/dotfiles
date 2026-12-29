#!/usr/bin/env bash
# rex-tab --on: a chat starts a session on another machine, once it is allowed on the Mac.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
start_servers
connect=$(new_session Connect)
here events --all --json > "$lab/events" 2>&1 & servers+=($!)
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 44

# An agent runs a command without a terminal, and hears what it prints.
cat > "$lab/asks.py" <<'PYTHON'
import subprocess, sys, time
said, *command = sys.argv[1:]
with open(said, "w") as out:
    out.write("ended %d\n" % subprocess.run(command, stdout=out, stderr=out, stdin=subprocess.DEVNULL, start_new_session=True).returncode)
time.sleep(600)
PYTHON
tells='echo "in $PWD for $REX_ASKED_BY: $0"; exec sleep 600'
# asks_from ANSWERS_IN MACHINE [HOST...]: a chat that asks for a session on the machine; prints its own session.
asks_from() { new_session Connect --shell none "${@:3}" -- /usr/bin/env python3 "$lab/asks.py" "$lab/$1" "$repo/agents/.local/bin/rex-tab" helper --on "$2" --cwd "$lab/found" -- sh -c "$tells" "two  words"; }
said() { grep -qF -- "$2" "$lab/$1"; }
popup_in() { block "$1" tree-popup; }
popup_says() { here block capture -b "$(popup_in "$1")" | grep -qF -- "$2"; }
type_into() { here block call write "$(jq -n --arg data "$2" '{$data}')" -b "$(popup_in "$1")" >/dev/null; }
runs() { here block capture -b "$1" | tr -d '\n' | grep -qF -- "$2"; }
host_of() { local id; for id in $(ids_in Connect); do here block list -s "$id" --json | jq -r --arg block "$1" '.blocks[] | select(.block_id == $block) | .host // "local"'; done; }

# Enter refuses: whoever types to the chat as the question opens presses it unawares.
refused=$(asks_from refused mac --host devbox)
until_true popup_says "$refused" "two  words" || until_true popup_says "$refused" "two  words" || fail "nothing asks to allow it: $(cat "$lab/refused")"
popup_says "$refused" "in $lab/found" || fail "the question does not say in which folder"
# From the question's own pane: a click on it goes there.
tells_of_question() { jq -e --arg block "$(popup_in "$refused")" 'select(.. | strings | . == $block) | select(.. | .title? // "" | strings | endswith("wants to run this on mac"))' "$lab/events" >/dev/null; }
until_true tells_of_question || fail "no notification tells of the question: $(cat "$lab/events")"
type_into "$refused" $'\r'
until_true said refused "ended 1" || fail "a refusal is no failure to the chat"
said refused "not allowed to start this on mac" || fail "the chat is not told that it was refused: $(cat "$lab/refused")"
[ "$(sessions_in Connect)" = 2 ] || fail "a refused session was started"

allowed=$(asks_from allowed mac --host devbox)
until_true popup_says "$allowed" "two  words" || until_true popup_says "$allowed" "two  words" || fail "the second chat's question did not open"
type_into "$allowed" $'\033[B'; sleep 0.3; type_into "$allowed" $'\r'
until_true said allowed "ended 0" || fail "the chat did not get its session: $(cat "$lab/allowed")"
helper=$(grep '^block:' "$lab/allowed")
[ "$(host_of "$helper")" = local ] || fail "it runs on $(host_of "$helper"), not on the Mac"
# The Mac knows the chat by this id, so what runs there can write to it.
until_true runs "$helper" "in $lab/found for $(block "$allowed" shell): two  words" || fail "it does not run as asked: $(here block capture -b "$helper")"
[ "$(sessions_in Connect)" = 4 ] || fail "the session is not in the chat's project"

# The Mac may start what it likes on the others.
asks_from from_mac devbox >/dev/null
until_true said from_mac "ended 0" || until_true said from_mac "ended 0" || fail "a chat on the Mac did not get its session: $(cat "$lab/from_mac")"
[ "$(host_of "$(grep '^block:' "$lab/from_mac")")" != local ] || fail "it does not run on devbox"

asks_from nowhere elsewhere --host devbox >/dev/null
until_true said nowhere "ended 1" || true
until_true said nowhere "Rex knows no machine elsewhere, only mac, devbox" || until_true said nowhere "only mac, devbox" || fail "an unknown machine is not told of: $(cat "$lab/nowhere")"
no_request_left() { [ -z "$(ls ~/.local/state/rex-tab)" ]; }
until_true no_request_left || fail "a request was left behind"
echo ok
