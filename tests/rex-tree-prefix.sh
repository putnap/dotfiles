#!/usr/bin/env bash
# The popup of the keys after ctrl+\ (ctrl+\ ?): that it shows every one of them in herdr's groups, that the next key does what
# it does without it, in the app and on the terminal it was opened over, and that / searches. A script stands in for the app.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
# What a pane of Rex finds, as prefix/start.sh completes it: a shell of yours may have another bun first.
PATH=/usr/bin:/bin:/usr/sbin:/sbin:/run/current-system/sw/bin:/opt/homebrew/bin
command -v bun >/dev/null || { echo "skipped: bun is not installed"; exit 0; }
patch linear/modules.js '${import.meta.dir}/../../../../herdr-app/.config/herdr-app/mods' "$repo/herdr-app/.config/herdr-app/mods"

# It owns the tree, as the app that shows one does, and writes down what it is asked to do.
cat > "$lab/app.lua" <<'LUA'
local actions = {}
for name in rex.args.actions:gmatch("%S+") do actions[#actions + 1] = { name = name } end
rex.call("client.keymap", { actions = actions })
rex.session.attach{ session_id = rex.args.session }
rex.session.own_block{ session_id = rex.args.session, block_ids = { rex.args.tree } }
rex.on("client_perform_requested", function(_, asked)
  local file = io.open(rex.args.told, "a")
  file:write(asked.action .. " " .. rex.json.encode(asked.args or {}) .. " " .. tostring(asked.block_id) .. "\n")
  file:close()
  rex.call("client.reply", { call_id = asked.call_id, result = {} })
end)
LUA
in_popup() { here block capture -b "$(popup)" 2>/dev/null || true; }
trap 'status=$?; [ $status -eq 0 ] || in_popup; stop' EXIT
shows_in_popup() { in_popup | grep -qF -- "$1"; }
hides_in_popup() { ! shows_in_popup "$1"; }
focused() { here do -s "$connect" --json -e 'local v = rex.session.view{ session_id = "'"$connect"'" } for _, w in ipairs(v.windows) do if w.window_id == v.active_window_id then return w.focused_block_id end end' | jq -r .; }
is_focused() { [ "$(focused)" = "$1" ]; }
told() { grep -qxF -- "$1" "$lab/told"; }
open_popup() {
  : > "$lab/told"
  here do -s "$connect" prefix_keys >/dev/null
  until_true popup || fail "the popup did not open"
  shown "$(popup)" 130 23
}
# does KEY WHAT: pressed in the popup, WHAT is asked of the app, and the terminal has the keys again.
does() {
  open_popup
  until_true shows_in_popup "ctrl+\\  then…" || fail "the popup shows nothing"
  type_in "$1"
  until_true told "$2" || { cat "$lab/told"; fail "$1 does not do: $2"; }
  no_popup || fail "the popup stays after $1"
  is_focused "$terminal" || fail "the terminal does not get the focus back after $1"
}

export REX_SERVER="unix://$lab/here.sock"
start_servers
connect=$(new_session Connect -c "$lab/pickitoo")
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 50
terminal=$(focused)
"$rex" -S "$REX_SERVER" do "$lab/app.lua" session="$connect" tree="$(block "$connect" tree)" told="$lab/told" --all \
  actions="client.tab.next client.tab.goto client.tab.close pane.send_key session.close pane.close" > "$lab/app.log" 2>&1 &
servers+=($!)
owned() { [ "$(here block call size -b "$(block "$connect" tree)" | jq -r .owner)" != null ]; }
until_true owned || fail "the stand-in for the app does not own the tree"

# Every key Rex has after ctrl+\, under herdr's groups. Those that say the same share a row, so each is looked for in its group.
open_popup
for part in "ctrl+\\  then…" Tabs Spaces Panes Agent Review "Git & links" App "c          new" ", T        rename" "& X        close" \
  "1…9        go to tab n" "s w ctrl-o go to…" "ctrl-g     new or open worktree" "v \\ |      split right" "o tab      next" "{          swap left" \
  "<          rename the session" "t          its terminal, and back" "R          answer hunk notes" "h          GitHub dashboard" \
  "/          search these keys" "?          all keys"; do
  until_true shows_in_popup "$part" || fail "the popup does not show \"$part\""
done
[ "$(in_popup | grep -E '^ *Tabs +Panes +Agent +Git & links *$' -c)" = 1 ] || fail "the groups are not side by side as in herdr"
lua_keys=$(here keymap --json | jq '[.. | objects | select(.keys? | type == "array" and length == 2 and .[0] == "ctrl+\\") | .keys[1]] | unique | length')
said=$(here do --json -e "package.path = '$lab/config/?.lua;' .. package.path local said = {} for _, group in ipairs(require('keys').AFTER_PREFIX) do for _, key in ipairs(group.keys) do said[#said + 1] = assert(key.says, key[1]) end end return said" | jq -r '.[]')
[ "$(grep -c . <<<"$said")" = "$lua_keys" ] || fail "not every one of the $lua_keys keys after ctrl+\\ says what it does"
while read -r says; do shows_in_popup "$says" || fail "the popup leaves out \"$says\""; done <<<"$said"

type_in $'\x1b'; until_true no_popup || fail "esc does not close it"
is_focused "$terminal" || fail "esc does not give the terminal the focus back"
open_popup; type_in q; until_true no_popup || fail "a key without a use does not close it"
[ ! -s "$lab/told" ] || fail "esc or q did something: $(cat "$lab/told")"

# Actions of the app, with what they are given, and one of init.lua's that asks the app in turn.
does n "client.tab.next {} $terminal"
does 3 "client.tab.goto {\"index\":3} $terminal"
does $'\x1c' "pane.send_key {\"key\":\"ctrl+\\\\\"} $terminal"
does D "session.close {} nil"
# One of init.lua's with what it is given.
panes() { here block list -s "$connect" --json | jq '[.blocks[] | select(.label == "shell")] | length'; }
panes_are() { [ "$(panes)" = "$1" ]; }
open_popup; type_in '|'; until_true panes_are 2 || fail "| does not split the pane"
here block close "$(focused)" >/dev/null; until_true panes_are 1 || fail "the new pane stayed"
until_true is_focused "$terminal" || fail "the terminal does not get the focus back once the new pane is gone"
# One of init.lua's that the tree does.
pinned() { jq -e '.pins | length > 0' "$lab/state/rex-tree/"*.json; }
open_popup; type_in m; until_true pinned || fail "m does not pin the chat"

# Keys typed at once, before the popup is drawn, wait for it.
: > "$lab/told"; here do -s "$connect" prefix_keys >/dev/null; until_true popup; type_in n
until_true told "client.tab.next {} $terminal" || fail "a key typed at once is lost"

# / narrows the groups by what a key does or by the key; enter does the first one left.
open_popup; type_in /; until_true shows_in_popup "search the keys after ctrl+\\" || fail "/ does not search"
type_in "GO TO TAB"; until_true hides_in_popup Panes || fail "typing does not narrow the groups"
shows_in_popup "1…9        go to tab n" || fail "the search hides what it is for"
type_in $'\r'; until_true told "client.tab.goto {\"index\":1} $terminal" || fail "enter does not do the first one left"
open_popup; type_in /; type_in $'\r'; sleep 0.5; popup >/dev/null || fail "enter without a search closes it"
type_in $'\x1b'; until_true no_popup || fail "esc does not close the search"
[ ! -s "$lab/told" ] || fail "an empty search did something"
echo "ok: the keys after ctrl+\\ in a popup"
