#!/usr/bin/env bash
# Claude's PreToolUse hook: a repository that uses worktrees keeps its main checkout on its
# default branch, so a session about to write there is told to move into a worktree first.
set -euo pipefail

main() {
  local input tool target folder
  input=$(cat)
  tool=$(jq -r '.tool_name' <<< "$input")
  target=$(written_path "$tool" "$input")
  [[ -n $target ]] || exit 0
  folder=$(existing_folder "$target")
  is_main_checkout "$folder" || exit 0
  ! is_edited_on_main "$folder" || exit 0
  uses_worktrees "$folder" || exit 0
  ! git -C "$folder" check-ignore -q "$target" || exit 0
  refuse "$(git -C "$folder" rev-parse --show-toplevel)"
}

# What the tool is about to write: the file it edits, or the session's folder when git is about
# to commit or make a branch there. Empty for everything else.
written_path() {
  local tool=$1 input=$2
  case "$tool" in
    Edit|Write|NotebookEdit) jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<< "$input";;
    Bash)
      if jq -r '.tool_input.command' <<< "$input" | grep -Eq "$GIT_WRITES"; then jq -r '.cwd' <<< "$input"; fi;;
  esac
}

GIT_WRITES='(^|[;&|[:space:]])git +(commit|switch +(-c|-C|--create)|checkout +(-b|-B))([[:space:]]|$)'

# A file not written yet has no folder of its own to ask git about.
existing_folder() {
  local folder=$1
  while [[ ! -d $folder ]]; do folder=$(dirname "$folder"); done
  printf '%s\n' "$folder"
}

# A linked worktree keeps its git directory inside the main checkout's.
is_main_checkout() {
  local own shared
  own=$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null) || return 1
  shared=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)
  [[ $own == "$shared" ]]
}

# Repositories worked on in their main checkout anyway: what is changed there is what runs, so it
# can be tried at once.
EDITED_ON_MAIN=("$HOME/dotfiles")

is_edited_on_main() {
  local top
  top=$(git -C "$1" rev-parse --show-toplevel)
  [[ " ${EDITED_ON_MAIN[*]} " == *" $top "* ]]
}

uses_worktrees() {
  [[ $(git -C "$1" worktree list --porcelain | grep -c '^worktree ') -gt 1 ]]
}

# Exit 2 stops the tool and hands the message to the agent.
refuse() {
  cat >&2 <<MESSAGE
$1 is the main checkout of a repository that uses worktrees: it stays on its default branch, so nothing is written here.
Move this session into a worktree first (the EnterWorktree tool, named for the work), then do this there. Reading here is fine.
MESSAGE
  exit 2
}

main
