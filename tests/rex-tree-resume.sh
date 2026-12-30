#!/usr/bin/env bash
# How the Rex tree brings a chat back: in the permission mode it last ran in, forks too; one that ended before its first
# message leaves its project, but a main chat starts anew. Then where a new chat is offered to start, and a port that could
# not be carried here.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch tree/server.lua 'host.endpoints[1]:match("^ssh://(.+)$")' host.label
patch tree/said.lua 'SECONDS, GIVE_UP_AFTER = 60, 50' 'SECONDS, GIVE_UP_AFTER = 2, 50'
# No other machine lets a port through; everything else it is asked runs here.
cat > "$lab/bin/ssh" <<'SSH'
#!/bin/sh
[ "$1" != -f ] || exit 255
for last; do :; done
exec sh -c "$last"
SSH
chmod +x "$lab/bin/ssh"; touch "$lab/opened" "$lab/notified"
transcripts="$lab/claude/projects/-work"; mkdir -p "$transcripts"
printf '{"type":"user","permissionMode":"default"}\n{"type":"user","permissionMode":"plan"}\n' > "$transcripts/orders.jsonl"
start_servers

chat() { new_session "$1" --shell none -c "$3" "${@:4}" -- "$lab/bin/claude" --resume "$2"; }
end_chat() { here block close "$(block "$1" shell)" >/dev/null; }
# started_in PROJECT: the session there that was not known before.
started_in() { comm -13 <(echo "$known") <(ids_in "$1"); }
one_started() { [ -n "$(started_in "$1")" ]; }
runs() { here block list -s "$1" --json | jq -r '.blocks[] | select(.label == "shell") | .block_id' | while read -r id; do here block capture -b "$id"; done | tr -d '\n' | grep -qF -- "$2"; }

connect=$(new_session Connect)
orders=$(chat Connect orders "$lab/pickitoo")
empty=$(chat Connect empty "$lab")
lead=$(chat Garden lead "$lab/found")
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 50
until_true shows "Chat orders" || fail "the chats are not listed"
sleep 3

here do -s "$orders" fork_beside >/dev/null
until_true runs "$orders" "--resume orders --permission-mode plan --fork-session" || fail "a fork does not run in the chat's mode"

# The main chat of Garden, by its menu.
open_project Garden
until_true shows "Chat lead" || fail "the other project's chat is not listed"
mouse from="$(line_of "Chat lead")" to="$(line_of "Chat lead")" button=right
until_true asks "Make main chat" || fail "no menu of the chat"
type_in j; sleep 0.3; type_in $'\r'
until_true hides "Chat lead" || fail "the chat did not become the main one"

# Its machine and folder come first, though the focus is in another project's.
click_at "$(line_of Garden)" 40
until_true asks "machine>" || fail "+ does not ask for a machine"
pick local
first_offered() { here block capture -b "$(popup)" | grep -F "$lab/" | head -1 | grep -qF "$lab/found"; }
until_true first_offered || fail "the main chat's folder is not offered first: $(here block capture -b "$(popup)")"
type_in $'\e'; until_true no_popup || fail "esc did not close the question"

open_project Connect
end_chat "$empty"; sleep 0.5
for id in $(here block list -s "$orders" --json | jq -r '.blocks[] | select(.label == "shell") | .block_id'); do here block close "$id" >/dev/null; done
until_true shows Ended || fail "a chat that ended is not kept"
until_true hides Idle || fail "a chat that ended is listed as running"
unfolds() { shows "Chat orders" || { click "$(line_of Ended)"; sleep 1; shows "Chat orders"; }; }
until_true unfolds || fail "the ended chats do not unfold"
until_true hides "Chat empty" || fail "a chat that ended before its first message is kept"
shows "Chat orders" || fail "a chat with a transcript was let go"
known=$(ids_in Connect)
click "$(line_of "Chat orders")"
until_true one_started Connect || fail "a click did not bring the chat back"
until_true runs "$(started_in Connect)" "started with: --resume orders --permission-mode plan" || fail "the chat did not come back in its mode"

# Claude asks about the folder first: until it is answered the chat is still listed as ended, and more clicks start no other.
asking=$(new_session Connect --shell none -c "$lab/pickitoo" -- "$lab/bin/claude" --resume asking)
printf '{"type":"user"}\n' > "$transcripts/asking.jsonl"
until_true shows "Chat asking" || fail "the chat is not listed"
sleep 3; mv "$lab/bin/claude" "$lab/bin/claude-known"
printf '#!/bin/sh\necho Trust this folder?\nexec sleep 600\n' > "$lab/bin/claude"; chmod +x "$lab/bin/claude"
end_chat "$asking"
known=$(ids_in Connect)
until_true shows Ended || fail "the chat did not end"
back() { shows "Chat asking" || { click "$(line_of Ended)"; sleep 1; shows "Chat asking"; }; }
until_true back || fail "the chat is not listed as ended"
mouse from="$(line_of "Chat asking")" to="$(line_of "Chat asking")" twice=1
until_true one_started Connect || fail "a click did not start the chat"
sleep 1.5; click "$(line_of "Chat asking")"; sleep 1.5
[ "$(started_in Connect | wc -l)" -eq 1 ] || fail "three clicks brought one chat back $(started_in Connect | wc -l) times"
mv "$lab/bin/claude-known" "$lab/bin/claude"

end_chat "$lead"
main_ended() { has_card "$(line_of Garden)" mark:ended; }
until_true main_ended || fail "the project does not show that its main chat ended"
sleep 4
known=$(ids_in Garden)
click "$(line_of Garden)"
until_true one_started Garden || fail "a click did not start the project's main chat"
until_true runs "$(started_in Garden)" "started with: in " || fail "a main chat without a transcript did not start anew: $(here block capture -b "$(block "$(started_in Garden)" shell)")"
main_runs() { ! main_ended; }
until_true main_runs || fail "the chat started anew is not the project's main one"

# A machine that can't be reached carries no port, and no page is opened.
catalog=$(chat Connect catalog "$lab/pickitoo" --host devbox)
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
here window new -s "$catalog" --json --host devbox --shell none -- /usr/bin/env python3 -m http.server --bind 127.0.0.1 "$port" >/dev/null
open_project Connect
globe_line() { tree | grep -A1 -F "Chat catalog" | grep -q $'\xee\xac\x81'; }
until_true globe_line || until_true globe_line || fail "a chat's server is not marked"
line=$(($(line_of "Chat catalog") + 1)); click_at "$line" "$(column_of "$line" $'\xee\xac\x81')"
notified() { grep -qF -- "$1" "$lab/notified"; }
until_true notified "No ports from devbox" || fail "a port that was not carried is not told"
[ ! -s "$lab/opened" ] || fail "a page was opened that can't be reached"

if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
