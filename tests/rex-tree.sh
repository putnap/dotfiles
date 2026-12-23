#!/usr/bin/env bash
# The Rex tree, on two throwaway Rex servers: the second stands in for devbox. Stand-in agents report their state
# as Claude does (OSC 7501); what the tree draws, and what its keys and clicks do, is read back from the server.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
config=$repo/rex/.config/rex
rex=${REX:-/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex}
[ -x "$rex" ] || { echo "skipped: Rex is not installed"; exit 0; }
# Short: a Unix socket's path has room for about 100 characters.
lab=$(mktemp -d /tmp/rextree.XXXXXX)
servers=()
stop() { kill "${servers[@]}" 2>/dev/null || true; wait 2>/dev/null || true; rm -rf "$lab"; }
trap stop EXIT

fail() { echo "FAIL: $1"; echo "--- tree"; tree || true; grep -E 'level=(WARN|ERROR)' "$lab/here.log" | tail -5; exit 1; }
here() { "$rex" -S "unix://$lab/here.sock" --autostart=false "$@"; }
devbox() { "$rex" -S "unix://$lab/devbox.sock" --autostart=false "$@"; }
serve() { "$rex" server run --listen "unix://$lab/$1.sock" --state-dir "$lab/$1" --config "$2" > "$lab/$1.log" 2>&1 & servers+=($!); }
until_true() { local i; for i in $(seq 25); do "$@" >/dev/null 2>&1 && return; sleep 0.2; done; return 1; }

# Sessions are named by id here: every chat is one, and those of a project share its name.
# block SESSION FLAVOR-PART: the first such block's id.
block() { here block list -s "$1" --json | jq -er --arg part "$2" 'first(.blocks[] | select(.flavor | contains($part)) | .block_id)'; }
trees() { here block list -s "$1" --json | jq '[.blocks[] | select(.flavor | contains("tree"))] | length'; }
tabs() { here window list -s "$1" --json | jq '.windows | length'; }
project_of() { here session list --json | jq -er --arg id "$1" '.sessions[] | select(.session_id == $id) | .label'; }
sessions_in() { here session list --json | jq --arg name "$1" '[.sessions[] | select(.label == $name)] | length'; }
tree() { here block capture -b "$(block "$connect" tree)"; }
shows() { tree | grep -qF -- "$1"; }
hides() { ! shows "$1"; }
new_session() { here new "$1" --json "${@:2}" | jq -er .session_id; }
# agent PROJECT STATE TITLE FOLDER: a chat, and a second tab in front of it, so a test can see it brought forward.
agent() {
  local session
  session=$(new_session "$1" --shell none -c "$4" "${@:5}" -- "$lab/agent.sh" "$2" "$3")
  here window new -s "$session" --json >/dev/null
  echo "$session"
}

cp -R "$config" "$lab/config"
sed -i.bak "s#\"ssh://\" .. machine#\"unix://$lab/\" .. machine .. \".sock\"#" "$lab/config/init.lua"
sed -i.bak "s#\$HOME/.local/bin/rex-tab#$repo/agents/.local/bin/rex-tab#" "$lab/config/tree/tabs.lua"
touch "$lab/empty.lua"
cat > "$lab/agent.sh" <<'AGENT'
#!/bin/bash
report=state=$1:app=claude-code
[ "$1" != blocked ] || report=$report:kind=permission:msg=$(printf 'git push' | base64)
printf '\033]0;✳ %s\007' "$2"
[ "$1" = unreported ] || printf '\033]7501;%s\033\\' "$report"
exec -a claude sleep 600
AGENT
chmod +x "$lab/agent.sh"
worktree="$lab/pickitoo/.claude/worktrees/eng-7284"
mkdir -p "$worktree"

serve devbox "$lab/empty.lua"
serve here "$lab/config/init.lua"
until_true here session list || fail "the server did not start"
until_true devbox session list || fail "the second server did not start"

connect=$(new_session Connect)
dotfiles=$(new_session Dotfiles)
wolt=$(agent Connect working "Wolt live orders" "$worktree")
until_true eval 'uber=$(agent Connect blocked "Uber provider url" "$lab/pickitoo" --host devbox)' || fail "devbox was not reached"
trendyol=$(agent Connect "done" "Trendyol catalog" "$lab/pickitoo" --host devbox)
sidebar=$(agent Dotfiles idle "Rex sidebar" "$lab")

# Every tab gets a tree, whoever opened it.
every_tab_has_one() { [ "$(trees "$connect")" = 1 ] && [ "$(trees "$wolt")" = 2 ] && [ "$(trees "$sidebar")" = 2 ]; }
until_true every_tab_has_one || fail "not every tab got one tree"

here block call resize '{"columns":40,"rows":40}' -b "$(block "$connect" tree)" >/dev/null
until_true shows "Rex sidebar" || fail "the other project's chat is missing"
order=$(tree | grep -oE 'Connect|Dotfiles|Needs input|Working|Ready for review|Idle|Shells' | tr '\n' ',')
[ "$order" = "Connect,Needs input,Working,Ready for review,Shells,Dotfiles,Idle,Shells," ] || fail "wrong order: $order"
shows "Uber provider url" || fail "the remote chat has no title"
shows "devbox · pickitoo" || fail "the remote chat does not say where it runs"
shows "needs approval: git push" || fail "a waiting chat does not say what for"
until_true shows "local · pickitoo · eng-7284" || fail "a worktree does not say its repository"
if tree | grep -q '✳'; then fail "Claude's own mark is still in a title"; fi

[ -n "${SHOW:-}" ] && tree

# A click goes to the chat, even in another project; one on a heading folds it.
line_of() { tree | grep -nF -- "$1" | head -1 | cut -d: -f1; }
# drag LINE LINE: pressed on one, let go on the other.
drag() { here do "$lab/drag.lua" session="$connect" block="$(block "$connect" tree)" from="$1" to="$2" >/dev/null; }
click() { drag "$1" "$1"; }
# The title in front in a session.
in_front() { here do -s "$1" --json -e 'local v = rex.session.view{ session_id = "'"$1"'" } for _, w in ipairs(v.windows) do if w.window_id == v.active_window_id then return rex.block(w.focused_block_id):title{}.title end end' | jq -r .; }
brought() { in_front "$1" | grep -qF -- "$2"; }
# The API counts cells from 0.
cat > "$lab/drag.lua" <<'LUA'
rex.session.attach_all{ event_scope = "session" }
local function mouse(action, line)
  rex.call("block.event", { session_id = rex.args.session, block_id = rex.args.block,
    event = { type = "mouse", payload = { action = action, button = "left", x = 4, y = line - 1 } } })
end
if not rex.args.unfocused then mouse("press", rex.args.from) end
if rex.args.to ~= rex.args.from then
  mouse("motion", rex.args.from)
  mouse("motion", rex.args.to)
end
mouse("release", rex.args.to)
LUA
click "$(line_of "Trendyol catalog")"
until_true brought "$trendyol" "Trendyol catalog" || fail "a click did not bring the chat forward: $(in_front "$trendyol")"
# The first click on a pane out of focus arrives as a release alone: Rex keeps the press.
here do "$lab/drag.lua" session="$connect" block="$(block "$connect" tree)" from="$(line_of "Rex sidebar")" to="$(line_of "Rex sidebar")" unfocused=true >/dev/null
until_true brought "$sidebar" "Rex sidebar" || fail "a click did not bring the other project's chat forward"
click "$(line_of "Needs input")"
until_true hides "Uber provider url" || fail "a click on a heading did not fold it"
click "$(line_of "Needs input")"
until_true shows "Uber provider url" || fail "a second click did not unfold it"

# A chat dragged onto another project moves there with its tabs; let go in its own project, it stays.
is_in() { [ "$(project_of "$1")" = "$2" ]; }
drag "$(line_of "Wolt live orders")" "$(line_of "Trendyol catalog")"; sleep 1
is_in "$wolt" Connect || fail "a chat let go in its own project left it"
drag "$(line_of "Wolt live orders")" "$(line_of "Dotfiles")"
until_true is_in "$wolt" Dotfiles || fail "a chat dragged onto another project did not move"
moved_in_tree() { [ "$(line_of "Wolt live orders")" -gt "$(line_of Dotfiles)" ]; }
until_true moved_in_tree || fail "the tree does not list the moved chat under its new project"
here do "$lab/drag.lua" session="$connect" block="$(block "$connect" tree)" from="$(line_of "Wolt live orders")" to="$(line_of "Connect")" unfocused=true >/dev/null
until_true is_in "$wolt" Connect || fail "the chat did not move back"
moved_back() { [ "$(line_of "Wolt live orders")" -lt "$(line_of Dotfiles)" ]; }
until_true moved_back || fail "the tree does not list the chat under its old project again"
[ "$(tabs "$wolt")" = 2 ] || fail "the chat lost a tab on the way"
# One on another machine too: Rex ends a remote program whose tab is handed to another session.
runs_on_devbox() { devbox block capture -b "$1" >/dev/null 2>&1; }
remote=$(for id in $(devbox session list --json | jq -r '.sessions[].session_id'); do devbox block list -s "$id" --json | jq -r '.blocks[].block_id'; done | sort | tr '\n' ' ')
drag "$(line_of "Trendyol catalog")" "$(line_of "Dotfiles")"
until_true is_in "$trendyol" Dotfiles || fail "a chat on another machine did not move"
below_dotfiles() { [ "$(line_of "$1")" -gt "$(line_of Dotfiles)" ]; }
until_true below_dotfiles "Trendyol catalog" || fail "the tree does not list the remote chat under its new project"
drag "$(line_of "Trendyol catalog")" "$(line_of "Connect")"
until_true is_in "$trendyol" Connect || fail "a chat on another machine did not move back"
for id in $remote; do runs_on_devbox "$id" || fail "moving a chat ended a program on its machine"; done

# The tree listens to the chats; asking each of them every second took longer than the second.
asked() { grep 'netapi_method=block.method' "$lab/here.log" | grep plugin=tree | grep -c "$(block "$1" terminal.shell)" || true; }
before=$(asked "$uber"); sleep 4
[ "$(asked "$uber")" = "$before" ] || fail "the tree asks a quiet chat on another machine again and again"
if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi

# A chat on another machine starts a session from a command that has no terminal, as an agent's have none. It
# lands in the chat's project, on its machine.
cat > "$lab/asks.py" <<'PYTHON'
import os, subprocess, sys, time
folder, rex_tab, said = sys.argv[1:]
with open(said, "w") as out:
    subprocess.run([rex_tab, "helper", "--cwd", folder, "--", "sh", "-c", "echo \"in $PWD: $0\"; exec sleep 600", "two  words"],
                   stdout=out, stderr=out, stdin=subprocess.DEVNULL, start_new_session=True)
time.sleep(600)
PYTHON
new_session Connect --shell none --host devbox -- /usr/bin/env python3 "$lab/asks.py" "$worktree" "$repo/agents/.local/bin/rex-tab" "$lab/said" >/dev/null
answered() { grep -q '^block:' "$lab/said"; }
until_true answered || until_true answered || fail "no session was started for the chat: $(cat "$lab/said")"
connect_has() { [ "$(sessions_in Connect)" = "$1" ]; }
until_true connect_has 6 || fail "expected the shell, three chats, the asker and one session, not $(sessions_in Connect)"
# The machine and the Mac each know a terminal by an id of their own; the chat is told its machine's.
helper=$(cat "$lab/said")
said_so() { devbox block capture -b "$helper" | tr -d '\n' | grep -qF "eng-7284: two  words"; }
until_true said_so || fail "the session does not run the command as asked: $(devbox block capture -b "$helper")"
# An id nobody waits for, as stray output might hold, runs nothing.
# Waited for: a request of another run, or of a chat of yours, may be there for a moment.
no_request_left() { [ -z "$(ls ~/.local/state/rex-tab)" ]; }
until_true no_request_left || fail "the request was left behind"
"$repo/agents/.local/bin/rex-tab" --begin 00000000000000000000000000000000 2>/dev/null && fail "an unknown id ran something"
devbox block close "$helper" >/dev/null
until_true connect_has 5 || fail "a session the chat ended stayed, empty"

# The step keys walk the chats as drawn, from the one in focus. Only an app can switch session, so the action's
# last step fails here; it has brought the chat forward in its own session by then.
step_from() { here do tree_step by="$2" -s "$1" >/dev/null 2>&1 || true; }
step_from "$trendyol" -1
brought "$wolt" "Wolt live orders" || fail "stepping back brought forward: $(in_front "$wolt")"
step_from "$wolt" -1
brought "$uber" "Uber provider url" || fail "stepping back again brought forward: $(in_front "$uber")"

# One key goes to the chat that waits, also from another project.
here do tree_next_waiting -s "$wolt" >/dev/null 2>&1 || true
until_true brought "$uber" "Uber provider url" || fail "the key did not bring the waiting chat forward"
here window new -s "$uber" --json >/dev/null

# Rex drops a "done" once it was seen; a chat that reports nothing is still a chat.
quiet=$(agent Dotfiles unreported "Seen and quiet" "$lab")
quiet_is_idle() { tree | grep -A5 -F "Idle" | grep -qF "Seen and quiet"; }
until_true quiet_is_idle || fail "a chat without a status is not listed as idle"
here session kill "$quiet" >/dev/null 2>&1 || here kill "$quiet" >/dev/null

# The tree keeps its width in a window of any size, until it is dragged: then every tree has the dragged width.
wide=$(block "$connect" tree)
beside=$(here session inspect "$connect" --json | jq -er --arg tree "$wide" 'first(.windows[].layers[0].layout.split | select(.before.block_id == $tree) | .after.block_id)')
share() { here session inspect "$connect" --json | jq -er --arg tree "$wide" 'first(.windows[].layers[0].layout.split | select(.before.block_id == $tree) | .ratio)'; }
share_is() { jq -en --argjson now "$(share)" --argjson wanted "$1" '($now - $wanted) | fabs < 0.004' >/dev/null; }
drawn() { here block call resize "{\"columns\":$2,\"rows\":40,\"cell_width_px\":$3,\"cell_height_px\":20}" -b "$1" >/dev/null; }
drag_to() { here do -s "$connect" -e 'local _, problem = rex.session.resize_pane{ direction = "horizontal", ratio = '"$1"', before_block_id = "'"$wide"'", after_block_id = "'"$beside"'" } if problem then error(problem) end' >/dev/null; }
stays() { until_true share_is "$1" || return 1; sleep 3; share_is "$1"; }
drawn "$wide" 80 8; drawn "$beside" 120 8
stays 0.2 || fail "40 of 200 columns is a share of 0.2, not $(share)"
drawn "$wide" 40 8; drawn "$beside" 180 16
stays 0.1 || fail "beside a pane zoomed to twice the size, 40 columns are not a share of $(share)"
drag_to 0.15
drawn "$wide" 60 8; drawn "$beside" 170 16
stays 0.15 || fail "a dragged tree went back to $(share)"
# Rex draws no pane under about 20 columns, however small its share.
narrow_or_widen() { here do tree_toggle -s "$connect" >/dev/null; }
narrow_or_widen
until_true share_is 0.01 || fail "the narrowed tree has a share of $(share)"
drawn "$wide" 20 8; drawn "$beside" 190 16
stays 0.01 || fail "the narrowed tree kept shrinking, to $(share)"
narrow_or_widen
until_true share_is 0.15 || fail "the tree did not widen from $(share)"
drawn "$wide" 60 8; drawn "$beside" 170 16
stays 0.15 || fail "the widened tree did not get its dragged width back: $(share)"

# A chat's session goes with its last tab, but the project stays when it was the only one.
end_all() { local id; for id in $(here block list -s "$1" --json | jq -r '.blocks[] | select(.flavor | contains("terminal")) | .block_id'); do here block close "$id" >/dev/null; done; }
end_all "$sidebar"
dotfiles_has() { [ "$(sessions_in Dotfiles)" = "$1" ]; }
until_true dotfiles_has 1 || fail "a chat without a tab left stayed"
end_all "$dotfiles"
no_tabs() { [ "$(tabs "$dotfiles")" = 0 ]; }
until_true no_tabs || fail "a tab with nothing but the tree stayed"
sleep 2.5
dotfiles_has 1 || fail "the project went with its last chat"
shows Dotfiles || fail "the tree does not list the empty project"

# A machine that goes away leaves its chats listed as unreachable, and the tree working.
kill "${servers[0]}"
until_true shows "devbox · unreachable" || fail "a lost machine's chats are not marked"
shows "Uber provider url" || fail "a lost machine's chat lost its title"
echo ok
