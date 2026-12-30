#!/usr/bin/env bash
# ctrl+h/j/k/l and ctrl+shift with an arrow in Rex, on throwaway servers: between panes and their borders, through a real
# Neovim's splits, here and on another machine, never into the tree; a key with nowhere to go is the program's. And the keys
# that swap panes or go round them, which leave the tree alone too.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
rex=${REX:-$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex}
[ -x "$rex" ] || { echo "skipped: Rex is not installed"; exit 0; }
lab=$(mktemp -d /tmp/rexpanes.XXXXXX)
servers=()
stop() { kill "${servers[@]}" 2>/dev/null || true; wait 2>/dev/null || true; rm -rf "$lab"; }
trap stop EXIT
fail() { echo "FAIL: $1"; for b in "$left" "$right"; do echo "--- $b"; here block capture -b "$b" | head -12; done; grep -E 'level=(WARN|ERROR)| WARN ' "$lab/here.log" | tail -4; exit 1; }
here() { "$rex" -S "unix://$lab/here.sock" --autostart=false "$@"; }
# Neovim's config alone: other programs write theirs where they find none.
mkdir "$lab/xdg"; ln -s "$repo/nvim/.config/nvim" "$lab/xdg/nvim"
serve() { XDG_CONFIG_HOME=$lab/xdg XDG_STATE_HOME=$lab/state "$rex" server run --listen "unix://$lab/$1.sock" --state-dir "$lab/$1" --config "$2" > "$lab/$1.log" 2>&1 & servers+=($!); }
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
press_arrow() {
  here api call client.key "{\"session_id\":\"$session\",\"block_id\":\"$(focused)\",\"key\":{\"action\":\"press\",\"key\":\"arrow_$1\",\"mods\":\"ctrl+shift\",\"text\":\"\"}}" >/dev/null
}
# width_of BLOCK: its share of the tab, in thousandths.
width_of() { here session inspect "$session" --json | jq --arg block "$1" '[.. | objects | select(.block_id? == $block and .rect?)][0].rect[2] * 1000 | round'; }
is_wider() { [ "$(width_of "$1")" -gt "$2" ]; }
split() { here split -s "$session" -b "$1" --split "$2" --json "${@:3}" | jq -r '.block_id // .block_ids[0]'; }
window_in() { here block capture -b "$1" | grep -oE 'window-[0-9]' | head -1; }
in_window() { [ "$(window_in "$1")" = "window-$2" ]; }

# keeps_keys: a program that shows the keys it gets.
session=$(here new Panes --json --shell none -c "$lab" -- cat -v | jq -r .session_id)
tree_of() { here block list -s "$session" --json | jq -er 'first(.blocks[] | select(.label == "tree") | .block_id)'; }
left=$(here block list -s "$session" --json | jq -r 'first(.blocks[] | select(.label == "shell") | .block_id)')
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
# start_of BLOCK: its left and top, in thousandths of the tab.
start_of() { here session inspect "$session" --json | jq -c --arg block "$1" '[.. | objects | select(.block_id? == $block and .rect?)][0].rect[:2] | map(. * 1000 | round)'; }
starts_at() { [ "$(start_of "$1")" = "$2" ]; }
# Only an app has the keys that are bound to an action by its name.
bound() { here keymap | grep -E "^$1 +swap_pane +\{\"direction\":\"$2\"\}" >/dev/null; }
for direction in left right up down; do bound "alt\+shift\+cmd\+$direction" "$direction" || fail "cmd+alt+shift+$direction does not swap panes"; done
swap() { here do swap_pane direction="$1" -s "$session" >/dev/null; }
tree_at=$(start_of "$(tree_of)"); left_at=$(start_of "$left"); right_at=$(start_of "$right"); below_at=$(start_of "$below")
swap left; sleep 0.6
starts_at "$left" "$left_at" && starts_at "$(tree_of)" "$tree_at" || fail "swapping left swapped a pane with the tree"
swap right; until_true starts_at "$left" "$right_at" || fail "swapping right did not swap the pane with the one on its right"
starts_at "$right" "$left_at" || fail "the other pane did not take its place"
has_focus "$left" || fail "the pane that was swapped lost the focus"
swap down; until_true starts_at "$left" "$below_at" || fail "swapping down did not swap the pane with the one below"
swap up; until_true starts_at "$left" "$right_at" || fail "swapping up did not swap it back"
swap left; until_true starts_at "$left" "$left_at" || fail "swapping left did not swap it back"
# Round the panes, the last to the first.
for next in "$right" "$below" "$left"; do
  here do next_pane -s "$session" >/dev/null
  until_true has_focus "$next" || fail "the key that goes round the panes did not go on to $next"
done
# To the last pane and back, in this tab and in another session's. A click on the tree in between is no pane of yours.
last() { here do last_pane -s "$1" >/dev/null 2>&1 || true; } # Only an app can switch session, which is its last step.
focus "$left"; focus "$below"
last "$session"; until_true has_focus "$left" || fail "the key did not go to the last pane"
last "$session"; until_true has_focus "$below" || fail "the key did not go back"
first=$session; other=$(here new Other --json --shell none -c "$lab" -- /bin/cat | jq -r .session_id)
last_in_history() { here api call server.focus_history.reverse '{}' | jq -r .block_id; }
session=$other; until_true tree_of || fail "no tree in the second session"
other_pane=$(here block list -s "$other" --json | jq -r 'first(.blocks[] | select(.label == "shell") | .block_id)')
here focus -s "$other" "$other_pane" >/dev/null
here focus -s "$other" "$(tree_of)" >/dev/null
until_true has_focus "$other_pane" || fail "the tree kept a focus that no click gave it"
session=$first; focus "$right"; here focus -s "$other" "$other_pane" >/dev/null
last "$other"; has_focus "$right" || fail "the key did not go to the last pane, of another session"
last "$first"; [ "$(last_in_history)" = "$right" ] || fail "the key did not go back to the other session"
here session kill "$other" >/dev/null; focus "$left"
# The border right of a pane moves; the tree's does not.
tree_width=$(width_of "$(tree_of)"); before=$(width_of "$left")
press_arrow right; until_true is_wider "$left" "$before" || fail "ctrl+shift+right did not move the border"
before=$(width_of "$right")
press_arrow left; until_true is_wider "$right" "$before" || fail "ctrl+shift+left did not move it back"
[ "$(width_of "$(tree_of)")" = "$tree_width" ] || fail "the tree changed its width with a border beside it"
here focus -s "$session" "$(tree_of)" >/dev/null
until_true has_focus "$left" || fail "the tree kept a focus that no click gave it"

type_command() { here block call write "$(jq -n --arg data ":$1"$'\r' '{$data}')" -b "$(focused)" >/dev/null; }
resizes_from() { local before; before=$(width_of "$1"); press_arrow left; sleep 0.5; is_wider "$1" "$before"; }
# through_neovim BLOCK: two splits side by side, then on to the pane on the left and back.
through_neovim() {
  focus "$1"
  until_true in_window "$1" 1 || fail "$2: Neovim did not start in its first split"
  press l; until_true in_window "$1" 2 || fail "$2: ctrl+l did not reach Neovim's second split"
  has_focus "$1" || fail "$2: ctrl+l left Neovim with a split to go to"
  press h; until_true in_window "$1" 1 || fail "$2: ctrl+h did not return to Neovim's first split"
  local before; before=$(width_of "$1")
  press_arrow left; sleep 1
  [ "$(width_of "$1")" = "$before" ] || fail "$2: ctrl+shift+left moved Rex's border, not that of Neovim's splits"
  press h; until_true has_focus "$left" || fail "$2: ctrl+h at Neovim's edge did not go to the pane on its left"
  press l; until_true has_focus "$1" || fail "$2: ctrl+l did not go back into Neovim"
  type_command only
  until_true resizes_from "$1" || fail "$2: with one window in Neovim, ctrl+shift+left did not move Rex's border"
}
here block close -s "$session" "$below" >/dev/null
here block close -s "$session" "$right" >/dev/null
nvim=(nvim -O "$lab/a.txt" "$lab/a.txt" -c 'set laststatus=3 | autocmd WinEnter * let &winbar = "" | let &winbar = "window-" . winnr()' -c 'let &winbar = "window-" . winnr()')
right=$(split "$left" right -- "${nvim[@]}")
through_neovim "$right" "here"
here block close -s "$session" "$right" >/dev/null
right=$(split "$left" right --host devbox -- "${nvim[@]}")
through_neovim "$right" "on another machine"

# A new pane is on the machine and in the folder of the one in focus, on the side asked for. Rex's own would be on this one.
here block close -s "$session" "$right" >/dev/null
mkdir "$lab/pickitoo"
right=$(split "$left" right --host devbox -c "$lab/pickitoo" -- /bin/cat)
place_of() { here block list -s "$session" --json | jq -r --arg block "$1" '.blocks[] | select(.block_id == $block) | .host'; }
folder_of() { here block call process -b "$1" | jq -r .foreground.cwd; }
until_true eval '[ "$(folder_of "$right")" = "$(cd "$lab/pickitoo" && pwd -P)" ]' || fail "the pane on the other machine is in $(folder_of "$right")"
split_from() { focus "$right"; here do split direction="$1" -s "$session" >/dev/null || fail "splitting $1 failed"; made=$(focused); [ "$made" != "$right" ] || fail "the new pane did not get the focus"; }
is_beside() { python3 -c 'import sys, json; (x, y), (left, top) = map(json.loads, sys.argv[2:]); sys.exit(not {"right": x > left, "left": x < left, "down": y > top, "up": y < top}[sys.argv[1]])' "$1" "$(start_of "$made")" "$(start_of "$right")"; }
for direction in right left down up; do
  split_from "$direction"
  [ "$(place_of "$made")" = "$(place_of "$right")" ] || fail "a pane split $direction is not on the machine it was split from"
  is_beside "$direction" || fail "a pane split $direction is not there"
  until_true eval '[ "$(folder_of "$made")" = "$(folder_of "$right")" ]' || fail "a pane split $direction is in $(folder_of "$made")"
  here block close -s "$session" "$made" >/dev/null
done
# After a cd too, of which the tree isn't told; a new tab alike.
elsewhere=$(cd "$lab/xdg" && pwd -P); shell=$(split "$right" right --host devbox -c "$lab/pickitoo")
is_in() { [ "$(folder_of "$1")" = "$2" ]; }
until_true is_in "$shell" "$(folder_of "$right")" || fail "the shell on the other machine did not start"
sleep 1; here block call write "$(jq -n --arg data "cd $elsewhere"$'\r' '{$data}')" -b "$shell" >/dev/null
until_true is_in "$shell" "$elsewhere" || fail "the shell did not change its folder"
focus "$shell"; here do split direction=right -s "$session" >/dev/null; made=$(focused)
until_true is_in "$made" "$elsewhere" || fail "after a cd the new pane is in $(folder_of "$made")"
here block close -s "$session" "$made" >/dev/null; focus "$shell"
known=$(here block list -s "$session" --json | jq -r '.blocks[] | select(.label == "shell") | .block_id' | sort)
here do new_tab -s "$session" >/dev/null
made=$(comm -13 <(echo "$known") <(here block list -s "$session" --json | jq -r '.blocks[] | select(.label == "shell") | .block_id' | sort))
until_true is_in "$made" "$elsewhere" || fail "after a cd the new tab is in $(folder_of "$made")"
[ "$(place_of "$made")" = "$(place_of "$shell")" ] || fail "the new tab is on another machine"
for block in "$made" "$shell"; do here block close -s "$session" "$block" >/dev/null; done
wide_or_tall() { here block call resize "{\"columns\":$1,\"rows\":$2,\"cell_width_px\":8,\"cell_height_px\":20}" -b "$right" >/dev/null; }
wide_or_tall 100 30; split_from auto; is_beside right || fail "a wide pane is not split into left and right"
here block close -s "$session" "$made" >/dev/null
wide_or_tall 60 40; split_from auto; is_beside down || fail "a tall pane is not split into top and bottom"
# Every key for it, also those Rex has itself.
if here keymap | grep -F "pane.split"; then fail "a key still splits as Rex does"; fi
[ "$(here keymap | grep -cE ' split +\{"direction"')" = 13 ] || fail "not every key splits: $(here keymap | grep split)"
if grep -q "callback failed" "$lab/here.log"; then fail "a handler raised an error"; fi
echo ok
