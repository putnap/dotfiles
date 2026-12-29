#!/usr/bin/env bash
# The globe of the Rex tree for servers that run detached, which Rex tells nothing of: one is the chat's that started it, else
# that of the chats in its checkout, the deepest one. Real servers on throwaway folders; the browser is a stand-in.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch tree/servers.lua 'ASKED_EVERY, GIVE_UP_AFTER = 60, 30' 'ASKED_EVERY, GIVE_UP_AFTER = 2, 30'
patch tree/actions.lua 'M.ask_app(window, "client.url.open", { url = url })' "rex.exec({ \"$lab/bin/open\", url })"
touch "$lab/opened"
start_servers

# serve_in FOLDER [REX_BLOCK]: in a session of its own, so in no terminal. Its port is in $lab/port.
cat > "$lab/detached.py" <<'PYTHON'
import http.server, os, sys
if os.fork(): os._exit(0)
os.setsid()
server = http.server.HTTPServer(("127.0.0.1", 0), http.server.SimpleHTTPRequestHandler)
with open(sys.argv[1] + ".part", "w") as told: told.write(f"{server.server_port} {os.getpid()}\n")
os.rename(sys.argv[1] + ".part", sys.argv[1])
server.serve_forever()
PYTHON
detached=()
trap '[ ${#detached[@]} -eq 0 ] || kill "${detached[@]}" 2>/dev/null; stop' EXIT
serve_in() {
  rm -f "$lab/port"
  (cd "$1" && env -u REX_BLOCK ${2:+REX_BLOCK="$2"} python3 "$lab/detached.py" "$lab/port" </dev/null >/dev/null 2>&1)
  until_true test -e "$lab/port" || fail "the server did not start"
  read -r port pid < "$lab/port"; detached+=("$pid")
}

connect=$(new_session Connect --shell none -c "$lab" -- /bin/cat)
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 50
chat() { new_session Connect --shell none -c "$2" -- "$lab/agent.sh" idle "$1" >/dev/null; }
chat "In main" "$lab/pickitoo"; chat "In worktree" "$worktree"
until_true shows "In worktree" || fail "the chats are not listed"
globe=$'\xee\xac\x81'
globe_at() { tree | grep -A1 -F -- "$1" | tail -1 | grep -q "$globe"; }
settled() { until_true "$@" || until_true "$@"; }

serve_in "$worktree"; in_worktree=$port
settled globe_at "In worktree" || fail "a detached server in the chat's checkout has no globe"
! globe_at "In main" || fail "a server in a worktree is told of the chat in the main checkout"
line=$(($(line_of "In worktree") + 1)); at=$(column_of "$line" "$globe")
mouse from="$line" moves=1 column="$((at - 1))"
says_port() { screen | head -2 | grep -qF "Listening on :$in_worktree"; }
until_true says_port || fail "the globe does not say its port"
click_at "$line" "$at"
until_true grep -qF "http://localhost:$in_worktree" "$lab/opened" || fail "a click on the globe did not open the server"

# Started by a chat, it is that one's wherever it works.
main_session=$(here session list --json | jq -r '.sessions[] | select(.label | endswith("In main")) | .session_id')
kill "$pid"
settled eval '! globe_at "In worktree"' || fail "the globe stayed when the server ended"
serve_in "$worktree" "$(block "$main_session" shell)"
settled globe_at "In main" || fail "a server a chat started is not told of that chat"
! globe_at "In worktree" || fail "a server a chat started is told of the other chat in its folder too"

if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
