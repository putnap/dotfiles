# Shared by the rex-tree*.sh tests, which source it: two throwaway Rex servers, the second standing in for devbox, with
# stand-ins for every program the tree starts, and what reads and clicks the tree.
repo=$(cd "$(dirname "$0")/.." && pwd -P)
rex=${REX:-$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex}
[ -x "$rex" ] || { echo "skipped: Rex is not installed"; exit 0; }
# Short: a Unix socket's path has room for about 100 characters.
lab=$(mktemp -d /tmp/rextree.XXXXXX)
servers=()
# Twice: a search a popup started may write its cache meanwhile.
stop() { kill "${servers[@]}" 2>/dev/null || true; wait 2>/dev/null || true; rm -rf "$lab"; sleep 0.5; rm -rf "$lab"; }
trap stop EXIT

fail() { echo "FAIL: $1"; echo "--- tree"; screen || true; grep -E 'level=(WARN|ERROR)| WARN ' "$lab/here.log" | tail -5; exit 1; }
here() { "$rex" -S "unix://$lab/here.sock" --autostart=false "$@"; }
devbox() { "$rex" -S "unix://$lab/devbox.sock" --autostart=false "$@"; }
# The state folder too: the tree remembers your own chats in yours.
serve() {
  PATH="$lab/bin:$PATH" XDG_CACHE_HOME="$lab/cache" XDG_STATE_HOME="$lab/state" CLAUDE_CONFIG_DIR="$lab/claude" \
    "$rex" server run --listen "unix://$lab/$1.sock" --state-dir "$lab/$1" --config "$2" >> "$lab/$1.log" 2>&1 &
  servers+=($!)
}
until_true() { local i; for i in $(seq 25); do "$@" >/dev/null 2>&1 && return; sleep 0.2; done; return 1; }

# Sessions are named by id here: every chat is one, and those of a project start with its name: "Connect › Wolt live orders".
# block SESSION tree|shell: the first one's id. Both are terminals; the label tells which.
block() { here block list -s "$1" --json | jq -er --arg label "$2" 'first(.blocks[] | select(.label == $label) | .block_id)'; }
trees() { here block list -s "$1" --json | jq '[.blocks[] | select(.label == "tree")] | length'; }
tabs() { here window list -s "$1" --json | jq '.windows | length'; }
project_of() { here session list --json | jq -er --arg id "$1" '.sessions[] | select(.session_id == $id) | .label | split(" › ")[0]'; }
sessions_in() { here session list --json | jq --arg name "$1" '[.sessions[] | select((.label | split(" › ")[0]) == $name)] | length'; }
ids_in() { here session list --json | jq -r --arg name "$1" '.sessions[] | select((.label | split(" › ")[0]) == $name) | .session_id' | sort; }
is_in() { [ "$(project_of "$1")" = "$2" ]; }
new_session() { here new "$1" --json "${@:2}" | jq -er .session_id; }
# The title in front in a session.
in_front() { here do -s "$1" --json -e 'local v = rex.session.view{ session_id = "'"$1"'" } for _, w in ipairs(v.windows) do if w.window_id == v.active_window_id then return rex.block(w.focused_block_id):title{}.title end end' | jq -r .; }
brought() { in_front "$1" | grep -qF -- "$2"; }

# The tree of the session $connect; below it the inbox, which stays in view.
screen() { here block capture -b "$(block "$connect" tree)"; }
tree() { screen | sed '/^ *Inbox /,$d'; }
inbox() { screen | sed -n '/^ *Inbox /,$p'; }
shows() { tree | grep -qF -- "$1"; }
hides() { ! shows "$1"; }
line_of() { tree | grep -nF -- "$1" | head -1 | cut -d: -f1; }
# mouse NAME=VALUE...: as drag.lua takes them.
mouse() { here do "$lab/drag.lua" session="$connect" block="$(block "$connect" tree)" "$@" >/dev/null; }
# drag LINE LINE: pressed on one, let go on the other.
drag() { mouse from="$1" to="$2"; }
click() { drag "$1" "$1"; }
# click_at LINE COLUMN: the first column being 1.
click_at() { mouse from="$1" to="$1" column="$(($2 - 1))"; }
# column_of LINE TEXT
column_of() { screen | sed -n "$1p" | python3 -c 'import sys; print(sys.stdin.read().index(sys.argv[1]) + 1)' "$2"; }
# open_project NAME: one is open at a time.
open_project() { until_true opens "$1" || fail "$1 did not open"; }
# Again when the tree was drawn anew just before the click.
opens() { is_open "$1" || { click "$(line_of "$1")"; sleep 0.6; is_open "$1"; }; }
is_open() { tree | grep -F -- "$1" | head -1 | grep -q $'\xee\xaa\xb4'; }

# has_card LINE KIND: whether a card or mark of this kind (cards.pl) is on the line; one is 20 points high.
has_card() { awk -v middle="$(($1 * 20 - 10))" -v kind="$2" 'index($1, kind) == 1 && $3 < middle && middle < $5 { found = 1 } END { exit !found }' "$lab/cards $(block "$connect" tree)"; }

popup() { block "$connect" tree-popup; }
no_popup() { ! popup; }
asks() { here block capture -b "$(popup)" | grep -qF -- "$1"; }
type_in() { here block call write "$(jq -n --arg data "$1" '{$data}')" -b "$(popup)" >/dev/null; }
# As a person does: enter once the list shows what was typed for.
pick() { type_in "$1"; until_true asks " 1/" || fail "$1 is not one of those offered"; type_in $'\r'; }

# The API counts cells from 0.
cat > "$lab/drag.lua" <<'LUA'
rex.session.attach_all{ event_scope = "session" }
local function mouse(action, line, button)
  rex.call("block.event", { session_id = rex.args.session, block_id = rex.args.block,
    event = { type = "mouse", payload = { action = action, button = button, x = rex.args.column or 3, y = line - 1 } } })
end
-- Of the click that gives a pane focus the app sends nothing but the focus, and before it the pointer's way there, unless
-- another app was in front.
if rex.args.unfocused then
  if rex.args.unfocused == "heard" then mouse("motion", rex.args.from, nil) end
  rex.session.focus_block{ session_id = rex.args.session, block_id = rex.args.block }
  return
end
if rex.args.moves then return mouse("motion", rex.args.from, nil) end
-- A click that leads to another session, whose tree then gets the focus with the pointer over it.
if rex.args.arrives_in then
  mouse("press", rex.args.from, "left")
  mouse("release", rex.args.from, "left")
  rex.sleep(0.2)
  rex.session.focus_block{ session_id = rex.args.arrives_in, block_id = rex.args.arrives_at }
  return
end
local button = rex.args.button or "left"
if rex.args.twice then
  mouse("press", rex.args.from, button)
  mouse("release", rex.args.from, button)
end
mouse("press", rex.args.from, button)
if rex.args.to ~= rex.args.from then
  mouse("motion", rex.args.from, button)
  mouse("motion", rex.args.to, button)
end
mouse("release", rex.args.to, button)
LUA

# What macOS says of the mouse. mouse_at COLUMN LINE SECONDS: where it is, and how long ago it was pressed.
# drags_to COLUMN LINE: where it goes next, held until let_go.
mouse_at() { echo "$@" > "$lab/mouse"; }
drags_to() { echo "$@" >> "$lab/mouse"; touch "$lab/held"; }
let_go() { rm "$lab/held"; }
# shown BLOCK COLUMNS ROWS [CELL_WIDTH]: as an app that draws it tells its size.
shown() { here block call resize "{\"columns\":$2,\"rows\":$3,\"cell_width_px\":${4:-8},\"cell_height_px\":20}" -b "$1" >/dev/null; }

# patch FILE FROM TO: this test's stand-in for something the Rex config names; it must be there.
patch() {
  grep -qF -- "$2" "$lab/config/$1" || { echo "FAIL: $1 no longer has $2, so the test would start the real one"; exit 1; }
  python3 - "$lab/config/$1" "$2" "$3" <<'PYTHON'
import sys
path, old, new = sys.argv[1:]
text = open(path).read()
open(path, "w").write(text.replace(old, new))
PYTHON
}
cp -R "$repo/rex/.config/rex" "$lab/config"
patch init.lua '"ssh://" .. machine' "\"unix://$lab/\" .. machine .. \".sock\""
patch init.lua '{ "claude" }' "{ \"$lab/bin/claude\" }"
patch tree/actions.lua '{ "claude" }' "{ \"$lab/bin/claude\" }"
patch tree/actions.lua 'exec hunk diff --watch --transparent-bg --agent-notes $base' "exec $lab/bin/hunk"
patch tree/tabs.lua '$HOME/.local/bin/rex-tab' "$repo/agents/.local/bin/rex-tab"
touch "$lab/empty.lua"
# The cards a tree shows behind its text, which a capture lacks: "kind left top right bottom" lines, in points. Put there
# whole, as a test may be reading them.
patch tree/pane.pl '  return show_cards(' "  if (open my \$told, '>', \"$lab/part \$ENV{REX_BLOCK}\") { print \$told map { \"@\$_\\n\" } @cards; close \$told; rename \"$lab/part \$ENV{REX_BLOCK}\", \"$lab/cards \$ENV{REX_BLOCK}\" }
  return show_cards("
# What the shelves at the foot tell, from a file for each ask; the real script is tested in rex-shelves-script.sh.
mkdir "$lab/shelves"
cat > "$lab/config/tree/shelves.sh" <<SHELVES
echo "\$*" >> "$lab/shelves/asked"
cat "$lab/shelves/\$1" 2>/dev/null
echo .
SHELVES

worktree="$lab/pickitoo/.claude/worktrees/eng-7284"
git init -q -b main "$lab/pickitoo"
git -C "$lab/pickitoo" -c user.name=test -c user.email=test@localhost commit -q --allow-empty -m start
git -C "$lab/pickitoo" worktree add -q -b feature/eng-7284-live-orders "$worktree"
echo changed > "$worktree/file"; git -C "$worktree" add file
mkdir "$lab/bin"
# Only the worktree's branch has a pull request; another was made before it.
cat > "$lab/bin/gh" <<'GH'
#!/bin/sh
case "$*" in *pull/5*) printf 'merged\t\thttps://github.com/example/example/pull/5\t\t5\tEarlier work\n'; exit ;; esac
case $PWD in */eng-7284) printf 'open\t\thttps://github.com/example/example/pull/1\thttps://linear.app/example/issue/ENG-7284\t1\tLive orders\n' ;; *) exit 1 ;; esac
GH
# What the search for repositories finds, instead of yours.
mkdir -p "$lab/found"
printf '#!/bin/sh\necho "%s/found/.git"\n' "$lab" > "$lab/bin/find"
printf '#!/bin/sh\necho "$*" >> "%s/opened"\n' "$lab" > "$lab/bin/open"
# It tells where the mouse is, or shows a notification.
printf '#!/bin/sh\nif [ "$1" = -l ]; then cat "%s/mouse"; while [ -e "%s/held" ]; do sleep 0.05; done; else printf "%%s\\n" "$*" >> "%s/notified"; fi\n' "$lab" "$lab" "$lab" > "$lab/bin/osascript"
# A program of its own: Rex names one by its file.
echo 'int pause(void); int main(void) { return pause(); }' | cc -w -x c -o "$lab/bin/hunk" -
# Claude: it says how it was started and how it is brought back (OSC 7577), then does what is typed: "state STATE", or
# "title TITLE". Anything else it only shows.
cat > "$lab/bin/claude" <<'CLAUDE'
#!/bin/bash
session=new-$$
[ "${1:-}" != --resume ] || session=$2
[ "${3:-}" != --fork-session ] || session=$2-fork
encoded() { printf '%s' "$1" | base64 | tr -d '\n'; }
title() { printf '\033]0;✳ %s\007' "$1"; }
state() { printf '\033]7501;state=%s:app=claude-code\033\\' "$1"; }
body="pid=$$:time=$(date +%s):argv=$(encoded "$0"),$(encoded --resume),$(encoded "$session")"
printf '\033]7577;%s:mac=%s\033\\' "$body" "$(printf '%s:%s' "$body" "$OSC7577_TOKEN" | shasum -a 256 | cut -d' ' -f1)"
title "Chat $session"
state idle
printf 'started with: %s\nin %s\n' "$*" "$PWD"
while read -r word rest; do
  case $word in state|title) "$word" "$rest" ;; esac
done
CLAUDE
chmod +x "$lab/bin/"{gh,find,open,osascript,claude}

start_servers() {
  serve devbox "$lab/empty.lua"
  serve here "$lab/config/init.lua"
  until_true here session list || fail "the server did not start"
  until_true devbox session list || fail "the second server did not start"
}

cat > "$lab/agent.sh" <<'AGENT'
#!/bin/bash
report=state=$1:app=claude-code
[ "$1" != blocked ] || report=$report:kind=permission:msg=$(printf 'git push' | base64)
printf '\033]0;✳ %s\007' "$2"
[ "$1" = unreported ] || printf '\033]7501;%s\033\\' "$report"
exec -a claude sleep 600
AGENT
chmod +x "$lab/agent.sh"
# agent PROJECT STATE TITLE FOLDER: a chat, and a second tab in front of it, so a test can see it brought forward.
agent() {
  local session
  session=$(new_session "$1" --shell none -c "$4" "${@:5}" -- "$lab/agent.sh" "$2" "$3") || return
  here window new -s "$session" --json >/dev/null
  echo "$session"
}

# A shell in each of two projects, three chats in the first, two of them on devbox, and one in the second.
start_agents() {
  connect=$(new_session Connect)
  dotfiles=$(new_session Dotfiles)
  wolt=$(agent Connect working "Wolt live orders" "$worktree")
  until_true eval 'uber=$(agent Connect blocked "Uber provider url" "$lab/pickitoo" --host devbox)' || fail "devbox was not reached"
  trendyol=$(agent Connect "done" "Trendyol catalog" "$lab/pickitoo" --host devbox)
  sidebar=$(agent Dotfiles idle "Rex sidebar" "$lab")
  until_true block "$connect" tree || fail "no tree"
  shown "$(block "$connect" tree)" 44 44
}
