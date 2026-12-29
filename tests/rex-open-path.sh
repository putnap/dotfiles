#!/usr/bin/env bash
# A path clicked in a chat's reply, on throwaway servers: rex-to-nvim, as Claude's mod runs it, has the file opened at its line
# in the tab's real Neovim, here and on another machine, or in one that floats; whatever is in the path, it is only a path;
# and text in a terminal that says the same opens nothing.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch tree/clicked.lua '$HOME/.local/bin/rex-to-nvim' "$repo/agents/.local/bin/rex-to-nvim"
# The page opener has its own test: rex-page.sh.
printf '#!/bin/bash\necho "$1 $("${@:3}")" >> "%s/pages"\n' "$lab" > "$lab/config/tree/page.sh"
# Neovim's config alone: other programs write theirs where they find none.
mkdir "$lab/xdg"; ln -s "$repo/nvim/.config/nvim" "$lab/xdg/nvim"
export XDG_CONFIG_HOME=$lab/xdg
start_servers

# A chat that runs rex-to-nvim on the file named in its next line, as the mod does on a click: without a terminal of its own.
mkdir "$lab/chat" "$lab/files"
cat > "$lab/chat/claude" <<CHAT
#!/bin/bash
printf '\033]0;✳ Paths\007\033]7501;state=idle:app=claude-code\033\\\\'
while read -r line column; do
  if [ "\$line" = say ]; then printf '%b' "\$column"; continue; fi
  perl -MPOSIX=setsid -e 'fork and do { wait; exit }; setsid(); exec @ARGV' "$repo/agents/.local/bin/rex-to-nvim" "\$(cat "$lab/clicked")" "\$line" "\$column" >> "$lab/said" 2>&1
done
CHAT
chmod +x "$lab/chat/claude"

# chat_on SESSION [HOST…]: a tab with a chat; its block.
chat_on() { new_session "$1" --shell none -c "$lab/files" "${@:2}" -- "$lab/chat/claude"; }
click() { printf '%s' "$1" > "$lab/clicked"; here block call write "$(jq -n --arg data "$2 $3"$'\r' '{$data}')" -s "$session" -b "$chat" >/dev/null; }
neovims() { ls "$lab/state/nvim/rex" 2>/dev/null | wc -l | tr -d ' '; }
is_up() { [ "$(neovims)" = 1 ] && ask_neovim 1; }
ask_neovim() { nvim --server "$lab"/state/nvim/rex/*.sock --remote-expr "$1"; }
shows_file() { [ "$(ask_neovim 'expand("%:p")')" = "$lab/files/$1" ]; }
at() { [ "$(ask_neovim 'line(".") . ":" . col(".")')" = "$1" ]; }
focused() { here session inspect "$session" --json | jq -r '.active_window_id as $w | .windows[] | select(.window_id == $w) | .focused_block_id'; }
has_focus() { [ "$(focused)" = "$1" ]; }
floating() { block "$session" tree-tool; }
float_shows() { here block capture -s "$session" -b "$(floating)" | grep -qF -- "$1"; }
no_float() { ! floating; }
opens_nothing() { sleep 1.5; shows_file "$1" && has_focus "$chat" && no_float; }

printf 'one\ntwo\nthree\nfour\n' > "$lab/files/plain.txt"

# in_a_tab NAME [HOST…]: with no Neovim there, then with one.
in_a_tab() {
  local where=$1; shift
  session=$(chat_on "$where" "$@") || fail "$where: no chat"
  connect=$session
  until_true block "$session" tree || fail "$where: no tree"
  chat=$(block "$session" shell)
  is_chat() { here block call program_status '{}' -s "$session" -b "$chat" | grep -q claude-code; }
  until_true is_chat || fail "$where: the chat did not start"
  sleep 1

  click "$lab/files/plain.txt" 3 2
  until_true float_shows three || fail "$where: no Neovim floats over a tab without one: $(cat "$lab/said")"
  # Any Neovim quit in the instant it is drawn hangs.
  sleep 1
  here block call write '{"data":"q"}' -s "$session" -b "$(floating)" >/dev/null
  until_true no_float || fail "$where: q did not close the float"
  until_true test "$(neovims)" = 0 || rm -f "$lab"/state/nvim/rex/*

  neovim=$(here split -s "$session" -b "$chat" --split right --json "$@" -- nvim | jq -r '.block_id // .block_ids[0]')
  until_true is_up || fail "$where: Neovim does not listen"
  sleep 1
  here focus -s "$session" "$chat" >/dev/null
  click "$lab/files/plain.txt" 3 2
  until_true shows_file plain.txt || fail "$where: the file did not open: $(cat "$lab/said")"
  at 3:2 || fail "$where: not at the line and column: $(ask_neovim 'line(".") . ":" . col(".")')"
  until_true has_focus "$neovim" || fail "$where: Neovim did not get the focus"
  no_float || fail "$where: another Neovim floats beside the one in the tab"
}

in_a_tab Here
hostile=("it's \"a\" | qall" '+qall' '-c quit' '$(touch pwned)' '`touch pwned`' '%' '# *.txt' $'new\nline' "x') | call system('touch pwned') | echo ('" '[a]{b,c}')
for name in "${hostile[@]}"; do
  printf 'one\ntwo\n' > "$lab/files/$name"
  click "$lab/files/$name" 2 1
  until_true shows_file "$name" || fail "a file named $(printf %q "$name") did not open: $(ask_neovim 'expand("%:p")')"
  at 2:1 || fail "a file named $(printf %q "$name") did not open at its line"
done
[ -z "$(find "$lab" "$repo" -maxdepth 2 -name pwned)" ] || fail "a path was run as a command"

# What a terminal prints: a request nobody made and one of a folder, said by the chat; and one that waits, said by a shell.
until_true has_focus "$neovim"
click "$lab/files/plain.txt" 1 1
until_true shows_file plain.txt || fail "the file did not open again"
shell=$(here split -s "$session" -b "$chat" --split below --json -- /bin/bash -c 'while read -r text; do printf "%b" "$text"; done' | jq -r '.block_id // .block_ids[0]')
type_into() { here block call write "$(jq -n --arg data "$2"$'\r' '{$data}')" -s "$session" -b "$1" >/dev/null; }
said() { printf '%s' "\\033]7501;state=idle:id=open-file/$1\\033\\\\"; }
request() { printf '1 1\n%s' "$2" > "$lab/state/rex-to-nvim/$1"; }
none=$(printf '0%.0s' $(seq 32)); folder=${none//0/1}; waits=${none//0/2}
request "$folder" "$lab/files"; request "$waits" "$lab/files/+qall"
sleep 1; here focus -s "$session" "$chat" >/dev/null
type_into "$chat" "say $(said "$none")"; opens_nothing plain.txt || fail "a request nobody made did something"
type_into "$chat" "say $(said "$folder")"; opens_nothing plain.txt || fail "a folder was opened"
type_into "$shell" "$(said "$waits")"; opens_nothing plain.txt || fail "text printed in a shell opened a file"
[ -f "$lab/state/rex-to-nvim/$waits" ] || fail "text printed in a shell reached a request"
type_into "$chat" "say $(said "$waits")"; until_true shows_file +qall || fail "the test's own signal is not one that works"
here session kill "$session" >/dev/null 2>&1 || here session close "$session" >/dev/null 2>&1 || true
until_true test "$(neovims)" = 0 || rm -f "$lab"/state/nvim/rex/*

in_a_tab Devbox --host devbox
# HOME is yours here, so a page is only asked for, under a name that is not there.
if grep -q "callback failed" "$lab/here.log"; then fail "a handler raised an error"; fi
echo ok
