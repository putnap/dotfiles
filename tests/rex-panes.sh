#!/usr/bin/env bash
# ctrl+h/j/k/l in Rex, on throwaway servers: between panes, through a real Neovim's splits, here and on another
# machine, never into the tree; a key with nowhere to go is the program's.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
rex=${REX:-/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex}
[ -x "$rex" ] || { echo "skipped: Rex is not installed"; exit 0; }
lab=$(mktemp -d /tmp/rexpanes.XXXXXX)
servers=()
stop() { kill "${servers[@]}" 2>/dev/null || true; wait 2>/dev/null || true; rm -rf "$lab"; }
trap stop EXIT
fail() { echo "FAIL: $1"; for b in "$left" "$right"; do echo "--- $b"; here block capture -b "$b" | head -12; done; grep -E 'level=(WARN|ERROR)| WARN ' "$lab/here.log" | tail -4; exit 1; }
here() { "$rex" -S "unix://$lab/here.sock" --autostart=false "$@"; }
serve() { XDG_CONFIG_HOME=$repo/nvim/.config "$rex" server run --listen "unix://$lab/$1.sock" --state-dir "$lab/$1" --config "$2" > "$lab/$1.log" 2>&1 & servers+=($!); }
until_true() { local i; for i in $(seq 40); do "$@" >/dev/null 2>&1 && return; sleep 0.2; done; return 1; }

cp -R "$repo/rex/.config/rex" "$lab/config"
sed -i.bak "s#\"ssh://\" .. machine#\"unix://$lab/\" .. machine .. \".sock\"#" "$lab/config/init.lua"
touch "$lab/empty.lua"
printf 'one\ntwo\n' > "$lab/a.txt"
left=- right=-
serve devbox "$lab/empty.lua"
serve here "$lab/config/init.lua"
until_true here session list || fail "the server did not start"

focused() { here session inspect "$session" --json | jq -r '.active_window_id as $w | .windows[] | select(.window_id == $w) | .focused_block_id'; }
has_focus() { [ "$(focused)" = "$1" ]; }
stays_on() { sleep 0.6; has_focus "$1"; }
focus() { here focus -s "$session" "$1" >/dev/null; has_focus "$1"; }
# Typed as in the app: the bindings come first.
press() {
  here api call client.key "{\"session_id\":\"$session\",\"block_id\":\"$(focused)\",\"key\":{\"action\":\"press\",\"key\":\"key_$1\",\"mods\":\"ctrl\",\"text\":\"\",\"unshifted_codepoint\":$(printf %d "'$1")}}" >/dev/null
}
split() { here split -s "$session" -b "$1" --split "$2" --json "${@:3}" | jq -r '.block_id // .block_ids[0]'; }
window_in() { here block capture -b "$1" | grep -oE 'window-[0-9]' | head -1; }
in_window() { [ "$(window_in "$1")" = "window-$2" ]; }

# keeps_keys: a program that shows the keys it gets.
session=$(here new Panes --json --shell none -c "$lab" -- cat -v | jq -r .session_id)
tree_of() { here block list -s "$session" --json | jq -er 'first(.blocks[] | select(.flavor | contains("tree")) | .block_id)'; }
left=$(here block list -s "$session" --json | jq -r 'first(.blocks[] | select(.flavor | contains("terminal")) | .block_id)')
until_true tree_of || fail "no tree"
right=$(split "$left" right -- cat -v)
below=$(split "$right" below -- cat -v)

focus "$left"
press l; until_true has_focus "$right" || until_true has_focus "$below" || fail "ctrl+l did not go right"
focus "$right"
press j; until_true has_focus "$below" || fail "ctrl+j did not go down"
press k; until_true has_focus "$right" || fail "ctrl+k did not go up"
press h; until_true has_focus "$left" || fail "ctrl+h did not go left"
press h; stays_on "$left" || fail "ctrl+h went into the tree"
got_key() { here block capture -b "$left" | grep -qF '^H'; }
until_true got_key || fail "a key with nowhere to go did not reach the program"
focus "$(tree_of)"
press l; until_true has_focus "$left" || fail "ctrl+l did not leave the tree"

# through_neovim BLOCK: two splits side by side, then on to the pane on the left and back.
through_neovim() {
  focus "$1"
  until_true in_window "$1" 1 || fail "$2: Neovim did not start in its first split"
  press l; until_true in_window "$1" 2 || fail "$2: ctrl+l did not reach Neovim's second split"
  has_focus "$1" || fail "$2: ctrl+l left Neovim with a split to go to"
  press h; until_true in_window "$1" 1 || fail "$2: ctrl+h did not return to Neovim's first split"
  press h; until_true has_focus "$left" || fail "$2: ctrl+h at Neovim's edge did not go to the pane on its left"
  press l; until_true has_focus "$1" || fail "$2: ctrl+l did not go back into Neovim"
}
here block close -s "$session" "$below" >/dev/null
here block close -s "$session" "$right" >/dev/null
nvim=(nvim -O "$lab/a.txt" "$lab/a.txt" -c 'set laststatus=3 | autocmd WinEnter * let &winbar = "" | let &winbar = "window-" . winnr()' -c 'let &winbar = "window-" . winnr()')
right=$(split "$left" right -- "${nvim[@]}")
through_neovim "$right" "here"
here block close -s "$session" "$right" >/dev/null
right=$(split "$left" right --host devbox -- "${nvim[@]}")
through_neovim "$right" "on another machine"
if grep -q "callback failed" "$lab/here.log"; then fail "a handler raised an error"; fi
echo ok
