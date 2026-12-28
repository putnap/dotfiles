#!/usr/bin/env bash
# Where a new Claude chat starts (the tree mod's cmd+n and its + buttons), in two fzf lists as the
# worktree picker: the machine, then a git repository on it. The repositories the sidebar has used
# come first (the one you are in leading), then every other found under the machine's home (those
# found last time at once, new ones once it is searched). Runs on
# this computer in the popup the tree mod opens, and writes "machine<TAB>folder" ("-" for this
# computer) to the choice file it reads once this exits.
set -euo pipefail

# This computer among machine names: an empty field would be lost in a tab-separated row.
HERE=-
# The repositories found on each machine last time, offered while it is searched again.
FOUND_DIR=${XDG_CACHE_HOME:-$HOME/.cache}/herdr-app
# Every main checkout under the machine's home; hidden folders, Library and node_modules aren't searched.
FIND_REPOS='find "$HOME" -maxdepth 5 \( -name Library -o -name node_modules -o \( -name ".*" ! -name .git \) \) -prune -o -type d -name .git -print -prune 2>/dev/null | sed "s#/\.git\$##"'

main() {
  choice=$1
  near_machine=${2:-$HERE}
  title=$3
  # "machine<TAB>folder" rows, the one you are in first.
  used=$4
  : >"$choice"
  machine=$(pick_machine) || exit 0
  folder=$(pick_repository "$machine") || exit 0
  printf '%s\t%s\n' "$machine" "$folder" >"$choice"
}

pick_machine() {
  local picked
  # As pick_repository's: a pick before hc lists every machine still counts.
  picked=$(fzf --exact --no-multi --height=100% \
    --prompt="$title · machine> " --header='enter: pick · esc: close' < <(machines | sed "s/^$HERE\$/local/")) || return 1
  if [ "$picked" = local ]; then printf '%s\n' "$HERE"; else printf '%s\n' "$picked"; fi
}

# The machine you are on first, then this computer, then every other in reach.
machines() {
  {
    printf '%s\n' "$near_machine" "$HERE"
    hc machine ls --json | jq -r '.machines[] | select(.state == "connected" and (.temporary | not)) | .name'
  } | awk '!seen[$0]++'
}

# "name<TAB>folder" rows, shown as both; prints the folder picked. The machine is searched for
# seconds over hc exec: awk flushes each row so the ones known show at once, and fzf reads them
# through a process substitution, which bash doesn't wait for, so a pick counts (fzf's status) and
# returns before the search ends.
pick_repository() {
  local machine=$1 picked
  picked=$(fzf --exact --no-multi --height=100% \
    --delimiter='\t' --with-nth=1,2 \
    --prompt="$title · $(shown "$machine")> " --header='enter: start Claude here · esc: close' \
    < <(repositories "$machine" | awk -F'\t' '!seen[$2]++ { print; fflush() }')) || return 1
  cut -f2 <<<"$picked"
}

# The ones used there, those found last time, then those found now, kept for next time.
repositories() {
  local machine=$1 found
  found="$FOUND_DIR/repositories-$(shown "$machine")"
  awk -F'\t' -v m="$machine" '$1 == m { print $2 }' <<<"$used" | named
  cat "$found" 2>/dev/null || true
  mkdir -p "$FOUND_DIR"
  on "$machine" sh -c "$FIND_REPOS" | named >"$found.part" && mv "$found.part" "$found"
  cat "$found" 2>/dev/null || true
}

named() {
  while read -r folder; do
    if [ -n "$folder" ]; then printf '%s\t%s\n' "${folder##*/}" "$folder"; fi
  done
}

shown() {
  if [ "$1" = "$HERE" ]; then printf 'local'; else printf '%s' "$1"; fi
}

# Runs a program on a machine.
on() {
  local machine=$1
  shift
  if [ "$machine" = "$HERE" ]; then "$@"; else hc exec --on "$machine" -- "$@"; fi
}

main "$@"
