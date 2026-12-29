#!/usr/bin/env bash
# A command Rex starts on the Mac, as a chat is, finds `rex` and `rex-tab`: the lines nix/.config/nix/flake.nix puts in
# every zsh's zshenv, run by a real Rex as a zsh of a throwaway home reads them.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
home=$lab/home
mkdir -p "$home/.local/bin"
printf '#!/bin/sh\n' > "$home/.local/bin/rex-tab"
chmod +x "$home/.local/bin/rex-tab"
# nix-darwin sets a fixed PATH first.
{ echo 'export PATH=/usr/bin:/bin'
  sed -n "/etc.\"zshenv.local\".text = ''/,/^ *'';/p" "$repo/nix/.config/nix/flake.nix" | sed '1d;$d'; } > "$home/.zshenv"
grep -q REX_BIN_DIR "$home/.zshenv" || fail "the flake has no such lines"

HOME=$home ZDOTDIR=$home SHELL=/bin/zsh serve here "$lab/empty.lua"
until_true here session list || fail "the server did not start"
here new chat -- sh -c "command -v rex rex-tab > '$lab/found.txt'; exec sleep 600" >/dev/null
until_true test -s "$lab/found.txt" || fail "neither is found"
[ "$(head -1 "$lab/found.txt")" -ef "$rex" ] || fail "rex is not the server's own: $(cat "$lab/found.txt")"
grep -qx "$home/.local/bin/rex-tab" "$lab/found.txt" || fail "rex-tab is not found: $(cat "$lab/found.txt")"

result=$(env -i HOME="$home" ZDOTDIR="$home" /bin/zsh -c 'print -r -- $PATH')
[[ $result != :* && $result != *::* ]] || fail "outside Rex an empty entry is in PATH: $result"
echo ok
