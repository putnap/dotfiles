#!/usr/bin/env bash
# install.sh on Linux gets zsh and Stow from apt when they are missing, and never asks for root when both are
# there. Runs the real script with a PATH that holds only stand-ins; git fails, which ends it at the next stage.
set -euo pipefail
script=$(cd "$(dirname "$0")/.." && pwd -P)/install.sh
scratch=$(mktemp -d /tmp/install-linux.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

fail() { echo "FAIL: $1"; cat "$scratch/output"; exit 1; }
stand_in() { printf '#!/bin/bash\n%s\n' "$2" > "$scratch/bin/$1"; chmod +x "$scratch/bin/$1"; }

# A fresh machine with the given commands installed.
machine() {
  rm -rf "$scratch/bin" "$scratch/home" "$scratch/sudo"
  mkdir -p "$scratch/bin" "$scratch/home"
  local tool
  for tool in bash basename cat cksum cut dirname grep mkdir mktemp mv rm sed tail touch tr; do
    ln -s "$(command -v "$tool")" "$scratch/bin/$tool"
  done
  stand_in uname 'echo Linux'
  stand_in curl 'exit 0'
  stand_in git 'echo "git: no network" >&2; exit 1'
  stand_in sudo "echo \"\$*\" >> '$scratch/sudo'"
  for tool in "$@"; do stand_in "$tool" 'exit 0'; done
}
# Piped in, as the curl line does.
install() { env -i HOME="$scratch/home" PATH="$scratch/bin" "$scratch/bin/bash" < "$script" > "$scratch/output" 2>&1 || true; }
reached_clone() { grep -q "git: no network" "$scratch/output"; }

machine
install
[ "$(cat "$scratch/sudo" 2>/dev/null)" = $'apt-get update\napt-get install -y zsh stow' ] || fail "both missing: apt installs both"
reached_clone || fail "both missing: goes on to the repo"

machine zsh
install
[ "$(tail -1 "$scratch/sudo" 2>/dev/null)" = "apt-get install -y stow" ] || fail "only stow missing: apt installs only it"

machine zsh stow
install
[ ! -e "$scratch/sudo" ] || fail "nothing missing: no root"
reached_clone || fail "nothing missing: goes on to the repo"

machine
stand_in sudo 'echo "no root here" >&2; exit 1'
install
grep -q "Installing zsh stow did not work" "$scratch/output" || fail "no root: says what did not work"
! reached_clone || fail "no root: stops there"

echo "ok"
