#!/usr/bin/env bash
# ctrl+\ ctrl+g: one fzf list of the repo's worktrees and the branches none holds, as herdr's
# new-worktree.sh, on every machine that has the repository (found by its origin): the focused
# space's first, another machine's rows ending in its name. A worktree opens (the space on it,
# else a new one); a branch gets a new worktree in a new space on its row's machine; a name no
# branch has, on the machine picked next (the focused space's first). Runs on this computer, in
# the popup the keys mod opens, which hands it the focused space's machine ("" for this computer)
# and folder.
set -euo pipefail

# This computer among machine names: an empty field would be lost in a tab-separated row.
HERE=-
# An origin as "owner/name", however it is written: git@host:owner/name.git, https://host/owner/name.
ORIGIN_NAME='s#\.git$##; s#^.*[:/]\([^/]*/[^/]*\)$#\1#'
# Run on a machine with an origin's name and ORIGIN_NAME: prints the main checkout under its
# home that has that origin. Hidden folders, Library and node_modules are not searched.
FIND_REPO='
find "$HOME" -maxdepth 5 \( -name Library -o -name node_modules -o \( -name ".*" ! -name .git \) \) -prune -o -type d -name .git -print -prune 2>/dev/null |
while read -r git; do
  repo=${git%/.git}
  name=$(git -C "$repo" remote get-url origin 2>/dev/null | sed "$2") || continue
  if [ "$name" = "$1" ]; then printf "%s\n" "$repo"; break; fi
done'

main() {
  focused_machine=${1:-}
  focused_machine=${focused_machine:-$HERE}
  folder=${2:-$PWD}
  top=$(on "$focused_machine" git -C "$folder" rev-parse --show-toplevel 2>/dev/null) || die "$folder is not in a git repository"
  common=$(on "$focused_machine" git -C "$folder" rev-parse --path-format=absolute --git-common-dir)
  repo=${common%/.git}
  places=$(places)
  choice=$(pick) || exit 0
  IFS=$'\t' read -r kind value machine place_repo <<<"$choice"
  if [ "$kind" = worktree ]; then open_checkout "$machine" "$place_repo" "$value"; else new_checkout "$machine" "$place_repo" "$value"; fi
}

die() {
  printf '\nworktree: %s\n' "$*" >&2
  # Hold the popup open long enough to read the error, but never block forever.
  read -r -s -n 1 -t 30 -p 'press any key to close ' _ || true
  exit 1
}

# Runs a program on a machine. A worktree of a large repository takes longer than hc's minute.
on() {
  local machine=$1
  shift
  if [ "$machine" = "$HERE" ]; then "$@"; else hc exec --on "$machine" --timeout 600 -- "$@"; fi
}

# machine<TAB>repo for each machine that has the repository: the focused space's, then the
# others in reach.
places() {
  local origin name machine found
  printf '%s\t%s\n' "$focused_machine" "$repo"
  origin=$(on "$focused_machine" git -C "$repo" remote get-url origin 2>/dev/null) || return 0
  name=$(sed "$ORIGIN_NAME" <<<"$origin")
  other_machines | while read -r machine; do
    found=$(on "$machine" bash -c "$FIND_REPO" bash "$name" "$ORIGIN_NAME" 2>/dev/null) || continue
    if [ -n "$found" ]; then printf '%s\t%s\n' "$machine" "$found"; fi
  done
}

# Every machine in reach but the focused space's.
other_machines() {
  {
    printf '%s\n' "$HERE"
    hc machine ls --json | jq -r '.machines[] | select(.state == "connected" and (.temporary | not)) | .name'
  } | grep -vxF -- "$focused_machine" || true
}

# Prints "kind<TAB>value<TAB>machine<TAB>repo" (a worktree's path, a branch's name); fails when
# nothing was chosen. fzf's 1 is only no match, so the typed text names a new branch, on the
# machine picked next; esc (130) chooses nothing.
pick() {
  local picked query line
  picked=$(rows | fzf --print-query --exact --no-multi --height=100% \
    --delimiter='\t' --with-nth=5 \
    --prompt="worktree in $(basename "$repo")> " \
    --header='enter: open, or a new worktree · a new name makes a branch' \
    --preview="bash $(printf %q "$0") --preview {1} {2} {3} {4}" \
    --preview-window=right:55%) || [ $? -eq 1 ] || return 1
  query=$(sed -n 1p <<<"$picked")
  line=$(sed -n 2p <<<"$picked")
  if [ -n "$line" ]; then
    cut -f1-4 <<<"$line"
  elif [ -n "$query" ]; then
    place=$(pick_place "$query") || return 1
    printf 'branch\t%s\t%s\n' "$query" "$place"
  else
    return 1
  fi
}

# Prints "machine<TAB>repo" for a new branch: asked when more than one machine has the repository,
# the focused space's first, so enter alone keeps it.
pick_place() {
  if [ "$(wc -l <<<"$places")" -eq 1 ]; then printf '%s\n' "$places"; return; fi
  while IFS=$'\t' read -r machine place_repo; do
    printf '%s\t%s\t%s  %s\n' "$machine" "$place_repo" "$(machine_name "$machine")" "$place_repo"
  done <<<"$places" |
    fzf --exact --no-multi --height=100% --delimiter='\t' --with-nth=3 --prompt="$1 on> " |
    cut -f1-2
}

machine_name() {
  if [ "$1" = "$HERE" ]; then printf 'this computer'; else printf '%s' "$1"; fi
}

# fzf's preview of a row: the last commits of the worktree, or of the branch in its repository.
preview() {
  local kind=$1 value=$2 machine=$3 place_repo=$4
  if [ "$kind" = worktree ]; then
    on "$machine" git -C "$value" log --oneline -12
  else
    on "$machine" git -C "$place_repo" log --oneline -12 "$value" --
  fi
}

# kind<TAB>value<TAB>machine<TAB>repo<TAB>what fzf shows: every place's worktrees (main first),
# then every place's branches.
rows() {
  local machine place_repo path branch suffix
  while IFS=$'\t' read -r machine place_repo; do
    suffix=$(tag "$machine")
    checkouts "$machine" "$place_repo" | while IFS=$'\t' read -r path branch; do
      printf 'worktree\t%s\t%s\t%s\t⑂ %s  %s%s\n' "$path" "$machine" "$place_repo" "$branch" "${path/#$HOME/\~}" "$suffix"
    done
  done <<<"$places"
  while IFS=$'\t' read -r machine place_repo; do
    suffix=$(tag "$machine")
    free_branches "$machine" "$place_repo" | while read -r branch; do
      printf 'branch\t%s\t%s\t%s\t  %s%s\n' "$branch" "$machine" "$place_repo" "$branch" "$suffix"
    done
  done <<<"$places"
}

# What a row on another machine than the focused space's ends in: that machine's name.
tag() {
  if [ "$1" = "$focused_machine" ]; then return 0; fi
  if [ "$1" = "$HERE" ]; then printf '  · this computer'; else printf '  · %s' "$1"; fi
}

# path<TAB>branch of every checkout git still has, the main one first.
checkouts() {
  on "$1" git -C "$2" worktree list --porcelain | awk '
    /^worktree / { path = substr($0, 10); branch = "(detached)" }
    /^branch /   { branch = substr($0, 19) }
    /^(bare|prunable)/ { path = "" }
    /^$/ { if (path != "") print path "\t" branch; path = "" }
    END  { if (path != "") print path "\t" branch }'
}

# Local first, then remote-only ones with their remote stripped, each newest first. git checks
# a branch out only once, so those a worktree holds are left out.
free_branches() {
  {
    on "$1" git -C "$2" for-each-ref --format='%(refname:short)' --sort=-committerdate refs/heads
    on "$1" git -C "$2" for-each-ref --format='%(refname:lstrip=3)' --sort=-committerdate refs/remotes | grep -vx HEAD
  } | awk '!seen[$0]++' | grep -vxF -f <(checkouts "$1" "$2" | cut -f2) || true
}

open_checkout() {
  local machine=$1 place_repo=$2 path=$3 id where
  id=$(spaces_on "$machine" "$place_repo" "$path")
  id=${id%%$'\n'*}
  where=(--folder "$path")
  if [ "$machine" != "$HERE" ]; then where+=(--machine "$machine"); fi
  if [ -n "$id" ]; then
    herdr-app do space.select --id "$id" >/dev/null
  else
    herdr-app do space.new "${where[@]}" >/dev/null
  fi
}

# The spaces whose first terminal is in this checkout, and not in one nested inside it.
spaces_on() {
  local machine=$1 place_repo=$2 path=$3 held id place
  held=$(checkouts "$machine" "$place_repo" | cut -f1)
  space_places "$machine" | while IFS=$'\t' read -r id place; do
    if [ "$(checkout_of "$held" "$place")" = "$path" ]; then printf '%s\n' "$id"; fi
  done
}

# id<TAB>folder of each space on a machine: where its first terminal is, else where it was made.
# The app names another machine's terminals machine/t7; that machine's own core says t7.
space_places() {
  local machine=$1 prefix=""
  if [ "$machine" != "$HERE" ]; then prefix="$machine/"; fi
  herdr-app ls | jq -r --arg machine "$machine" --arg here "$HERE" --arg prefix "$prefix" --slurpfile core <(on "$machine" hc ls --json) '
    ($core[0].terminals | map({ ($prefix + .address): .cwd }) | add // {}) as $cwd
    | .spaces[] | select((.machine // $here) == $machine)
    | [.id, ([.tabs[].terminals[].terminal | ($cwd[.] // empty)] | first) // .folder] | @tsv'
}

# The deepest of these checkouts holding the folder, or nothing.
checkout_of() {
  awk -v at="$2" '
    at == $0 || index(at, $0 "/") == 1 { if (length($0) > length(best)) best = $0 }
    END { print best }' <<<"$1"
}

new_checkout() {
  local machine=$1 place_repo=$2 branch=$3 path
  path=$(checkout_path "$machine" "$place_repo" "$branch")
  printf '\n  Creating worktree %s%s…\n' "$branch" "$(tag "$machine")"
  add_worktree "$machine" "$place_repo" "$branch" "$path" || die "git worktree add failed"
  herdr-app do space.new "$(space_args "$machine" "$place_repo" "$path")" >/dev/null || die "herdr-app could not open $path"
}

# In the folder the repo's worktrees mostly are, else beside the main checkout as
# <repo>-<branch's last part>, as herdr's new-worktree.sh decides it.
checkout_path() {
  local machine=$1 place_repo=$2 name=${3##*/} beside parent
  beside=$(dirname "$place_repo")
  parent=$(checkouts "$machine" "$place_repo" | tail -n +2 | while IFS=$'\t' read -r path _; do dirname "$path"; done |
    sort | uniq -c | sort -rn | sed -n '1s/^ *[0-9][0-9]* //p')
  parent=${parent:-$beside}
  if [ "$parent" = "$beside" ]; then
    printf '%s/%s-%s\n' "$parent" "$(basename "$place_repo")" "$name"
  else
    printf '%s/%s\n' "$parent" "$name"
  fi
}

# A branch is checked out as it is, tracks the remote one, or starts from HEAD: the checkout
# you are in on the focused space's machine, the main checkout on another.
add_worktree() {
  local machine=$1 place_repo=$2 branch=$3 path=$4 from=$2 remote
  if [ "$machine" = "$focused_machine" ]; then from=$top; fi
  remote=$(on "$machine" git -C "$place_repo" for-each-ref --count=1 --format='%(refname:short)' "refs/remotes/*/$branch")
  if on "$machine" git -C "$place_repo" show-ref --verify --quiet "refs/heads/$branch"; then
    on "$machine" git -C "$from" worktree add "$path" "$branch"
  elif [ -n "$remote" ]; then
    on "$machine" git -C "$from" worktree add --track -b "$branch" "$path" "$remote"
  else
    on "$machine" git -C "$from" worktree add -b "$branch" "$path" HEAD
  fi
}

# space.new's arguments: the new space's terminal runs the repo's worktree setup (paseo.json's
# worktree.setup) in a login shell for its PATH, then stays a shell; a failed setup stays readable.
space_args() {
  local machine=$1 place_repo=$2 path=$3 setup named=""
  if [ "$machine" != "$HERE" ]; then named=$machine; fi
  setup=$(on "$machine" cat "$place_repo/paseo.json" 2>/dev/null | jq -r '.worktree.setup // empty' 2>/dev/null || true)
  jq -nc --arg folder "$path" --arg setup "$setup" --arg machine "$named" '
    {folder: $folder}
    + (if $setup == "" then {} else {argv: ["/bin/sh", "-c", "exec \"${SHELL:-/bin/zsh}\" -lic \"$1\"", "sh", "\($setup); exec \"$SHELL\" -l"]} end)
    + (if $machine == "" then {} else {machine: $machine} end)'
}

if [ "${1:-}" = --preview ]; then
  preview "$2" "$3" "$4" "$5"
else
  main "$@"
fi
