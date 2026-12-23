#!/usr/bin/env bash
# .zshrc on Linux finds the tools mise installed when the login PATH lacks them, and leaves a PATH that has them
# as it is. Sources the real .zshrc as Linux, with zinit and the prompt's program as stand-ins.
set -euo pipefail
zshrc=$(cd "$(dirname "$0")/.." && pwd -P)/zsh/.zshrc
scratch=$(mktemp -d /tmp/zshrc-linux.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
shims=$scratch/.local/share/mise/shims
mkdir -p "$shims" "$scratch/.local/share/zinit/zinit.git"
echo 'zinit() { :; }' > "$scratch/.local/share/zinit/zinit.git/zinit.zsh"
printf '#!/bin/sh\necho "PROMPT=themed"\n' > "$shims/oh-my-posh"
chmod +x "$shims/oh-my-posh"

fail() { echo "FAIL: $1"; exit 1; }
# What a shell that starts with the given OSTYPE and PATH ends up with.
shell() {
  env -i HOME="$scratch" TERM=dumb PATH="$2" "$(command -v zsh)" -f -c \
    "OSTYPE=$1; source '$zshrc' 2>/dev/null; print -r -- \"RESULT \$PROMPT \$PATH\"" 2>/dev/null | grep '^RESULT '
}

result=$(shell linux-gnu /usr/bin:/bin) || fail "the shell did not start"
[[ $result == "RESULT themed "*"$shims:"* ]] || fail "a bare PATH: the tools are found: $result"

result=$(shell linux-gnu "/first:$shims:/usr/bin:/bin") || fail "the shell did not start"
[[ $result == *" "*"/first:$shims:"* && $(grep -o "$shims" <<< "$result" | wc -l) -eq 1 ]] || fail "a PATH that has them stays: $result"

result=$(shell darwin25 /usr/bin:/bin) || fail "the shell did not start"
[[ $result != *"$shims"* ]] || fail "a Mac's PATH has no shims: $result"

echo "ok"
