#!/usr/bin/env bash
# The worktrees of the repository you are in, in a floating pane (popup.lua), after herdr-app's git-worktree mod. The answer
# goes to a file; closed without one, it stays empty.
#   worktree.sh pick ANSWER MACHINES MACHINE FOLDER     "machine<TAB>folder<TAB>setup": a worktree, on whichever machine has the
#       repository; a new one is made for a branch none holds, or a new name, and says what its repository sets one up with
#   worktree.sh remove ANSWER MACHINES MACHINE FOLDER   "machine<TAB>folder<TAB>lost": said yes to, knowing what is lost
# MACHINES: "name<TAB>how ssh knows it" lines, nothing for this computer.
set -euo pipefail
PATH=$PATH:/run/current-system/sw/bin:/opt/homebrew/bin
here=$(cd "$(dirname "$0")" && pwd -P)

# An origin as "owner/name", however it is written: git@host:owner/name.git, https://host/owner/name.
ORIGIN_NAME='s#\.git$##; s#^.*[:/]\([^/]*/[^/]*\)$#\1#'
# With an origin's name and ORIGIN_NAME: the main checkout under a machine's home that has it.
FIND_REPO='
find "$HOME" -maxdepth 5 \( -name Library -o -name node_modules -o \( -name ".*" ! -name .git \) \) -prune -o -type d -name .git -print -prune 2>/dev/null |
while read -r git; do
  repo=${git%/.git}
  name=$(git -C "$repo" remote get-url origin 2>/dev/null | sed "$2") || continue
  if [ "$name" = "$1" ]; then printf "%s\n" "$repo"; break; fi
done'

pick() {
  local answer=$1 choice kind value on_machine repository
  read_place "${@:2}"
  repo=${common%/.git}
  places=$(places)
  choice=$(choose) || return 0
  IFS=$'\t' read -r kind value on_machine repository <<<"$choice"
  if [ "$kind" = branch ]; then value=$(new_checkout "$on_machine" "$repository" "$value") || die "git could not make the worktree"; fi
  printf '%s\t%s\t%s' "$on_machine" "$value" "$([ "$kind" = worktree ] || setup_of "$on_machine" "$repository")" > "$answer"
}

# Sets where you are: machine, top = its checkout, common = its repository's .git folder.
read_place() {
  machines=$1 machine=$2 folder=$3
  top=$(on "$machine" git -C "$folder" rev-parse --show-toplevel 2>/dev/null) || die "$folder is not in a git repository"
  common=$(on "$machine" git -C "$folder" rev-parse --path-format=absolute --git-common-dir)
}

# Stays until it was read.
die() {
  printf '\n  %s\n\n  any key closes this ' "$*" >&2
  read -r -s -n 1 -t 60 || true
  exit 1
}

# on MACHINE WORD...
on() {
  local ssh word remote=""
  ssh=$(awk -F'\t' -v machine="$1" '$1 == machine { print $2 }' <<<"$machines")
  shift
  if [ -z "$ssh" ]; then "$@"; return; fi
  for word; do remote+="'${word//\'/\'\\\'\'}' "; done
  ssh -o BatchMode=yes -o ConnectTimeout=5 "$ssh" "$remote" </dev/null
}

# "machine<TAB>repository" of each that has it, yours first.
places() {
  local origin name other found
  printf '%s\t%s\n' "$machine" "$repo"
  origin=$(on "$machine" git -C "$repo" remote get-url origin 2>/dev/null) || return 0
  name=$(sed "$ORIGIN_NAME" <<<"$origin")
  cut -f1 <<<"$machines" | grep -vxF -- "$machine" | while read -r other; do
    found=$(on "$other" bash -c "$FIND_REPO" bash "$name" "$ORIGIN_NAME" 2>/dev/null) || continue
    if [ -n "$found" ]; then printf '%s\t%s\n' "$other" "$found"; fi
  done
}

# Prints "worktree|branch<TAB>its folder or name<TAB>machine<TAB>repository". fzf fails with 1 when what was typed is none
# of them: that names a new branch.
choose() {
  local picked name place
  export machines
  picked=$(rows | fzf --print-query --exact --no-multi --height=100% --layout=reverse --delimiter='\t' --with-nth=5 \
    --prompt="worktree in ${repo##*/}> " --header='enter: open it, or make one for the branch · a new name makes a branch · esc: close' \
    --preview="bash $(printf %q "$here/worktree.sh") preview {1} {2} {3} {4}" --preview-window=right:45%) || [ $? -eq 1 ] || return 1
  name=$(sed -n 1p <<<"$picked")
  picked=$(sed -n 2p <<<"$picked")
  if [ -n "$picked" ]; then cut -f1-4 <<<"$picked"; return; fi
  [ -n "$name" ] || return 1
  place=$(choose_place "$name") || return 1
  printf 'branch\t%s\t%s\n' "$name" "$place"
}

choose_place() {
  if [ "$(wc -l <<<"$places")" -eq 1 ]; then printf '%s\n' "$places"; return; fi
  fzf --exact --no-multi --height=100% --layout=reverse --delimiter='\t' --prompt="$1 on> " <<<"$places"
}

preview() {
  if [ "$1" = worktree ]; then on "$3" git -C "$2" log --oneline -12; else on "$3" git -C "$4" log --oneline -12 "$2" --; fi
}

# Every place's worktrees, the main one first, then its branches; the fifth field is what shows.
rows() {
  local of path branch on_other
  while IFS=$'\t' read -r of repository; do
    on_other=$([ "$of" = "$machine" ] || printf '  · %s' "$of")
    checkouts "$of" "$repository" | while IFS=$'\t' read -r path branch; do
      printf 'worktree\t%s\t%s\t%s\t⑂ %s  %s%s\n' "$path" "$of" "$repository" "$branch" "${path/#$HOME/\~}" "$on_other"
    done
  done <<<"$places"
  while IFS=$'\t' read -r of repository; do
    on_other=$([ "$of" = "$machine" ] || printf '  · %s' "$of")
    free_branches "$of" "$repository" | while read -r branch; do
      printf 'branch\t%s\t%s\t%s\t  %s%s\n' "$branch" "$of" "$repository" "$branch" "$on_other"
    done
  done <<<"$places"
}

# "folder<TAB>branch" of every checkout git still has, the main one first.
checkouts() {
  on "$1" git -C "$2" worktree list --porcelain | awk '
    /^worktree / { path = substr($0, 10); branch = "(detached)" }
    /^branch /   { branch = substr($0, 19) }
    /^(bare|prunable)/ { path = "" }
    /^$/ { if (path != "") print path "\t" branch; path = "" }
    END  { if (path != "") print path "\t" branch }'
}

# Those no worktree holds, as git checks one out only once: the local ones, then those only a remote has, newest first.
free_branches() {
  {
    on "$1" git -C "$2" for-each-ref --format='%(refname:short)' --sort=-committerdate refs/heads
    on "$1" git -C "$2" for-each-ref --format='%(refname:lstrip=3)' --sort=-committerdate refs/remotes | grep -vx HEAD
  } | awk '!seen[$0]++' | grep -vxF -f <(checkouts "$1" "$2" | cut -f2) || true
}

# new_checkout MACHINE REPOSITORY BRANCH: prints its folder.
new_checkout() {
  local path
  path=$(checkout_path "$@")
  printf '\n  Making the worktree %s on %s…\n' "$3" "$1" >&2
  add_worktree "$@" "$path" >&2 || return 1
  printf '%s' "$path"
}

# Where the repository's worktrees mostly are, else beside it as <repository>-<the branch's last part>.
checkout_path() {
  local name=${3##*/} beside parent
  beside=$(dirname "$2")
  parent=$(checkouts "$1" "$2" | tail -n +2 | while IFS=$'\t' read -r path _; do dirname "$path"; done |
    sort | uniq -c | sort -rn | sed -n '1s/^ *[0-9][0-9]* //p')
  if [ -z "$parent" ] || [ "$parent" = "$beside" ]; then printf '%s/%s-%s' "$beside" "${2##*/}" "$name"; else printf '%s/%s' "$parent" "$name"; fi
}

# A branch as it is, one that tracks a remote's, or a new one from where you are; on another machine from its main checkout.
add_worktree() {
  local from=$2 remote
  if [ "$1" = "$machine" ]; then from=$top; fi
  remote=$(on "$1" git -C "$2" for-each-ref --count=1 --format='%(refname:short)' "refs/remotes/*/$3")
  if on "$1" git -C "$2" show-ref --verify --quiet "refs/heads/$3"; then on "$1" git -C "$from" worktree add "$4" "$3"
  elif [ -n "$remote" ]; then on "$1" git -C "$from" worktree add --track -b "$3" "$4" "$remote"
  else on "$1" git -C "$from" worktree add -b "$3" "$4" HEAD; fi
}

# As Paseo reads it.
setup_of() {
  on "$1" cat "$2/paseo.json" 2>/dev/null | jq -r '.worktree.setup // empty' 2>/dev/null || true
}

remove() {
  local answer=$1 facts refused key
  read_place "${@:2}"
  printf '\n  Looking at %s…\n' "$top"
  facts=$(on "$machine" bash -c "$(cat "$here/worktree-remove.sh")" bash facts "$top") || die "git could not tell about $top"
  refused=$(fact refused "$facts")
  [ -z "$refused" ] || die "$refused"
  printf '\033[2J\033[H\n  \033[1mDelete this worktree?\033[0m\n\n'
  printf '  Folder   %s\n' "$top"
  tell_branch "$facts"
  tell_lost "$facts"
  printf '\n  enter: delete it · any other key: keep it '
  IFS= read -r -s -n 1 key
  if [ -z "$key" ]; then printf '%s\t%s\t%s' "$machine" "$top" "$(fact lost "$facts")" > "$answer"; fi
}

fact() { sed -n "s/^$1	//p" <<<"$2"; }

tell_branch() {
  local branch unpushed remote merged
  branch=$(fact branch "$1") unpushed=$(fact unpushed "$1") remote=$(fact remote "$1") merged=$(fact merged "$1")
  if [ -z "$branch" ]; then return; fi
  printf '  Branch   %s%s\n' "$branch" "$([ "$unpushed" = 0 ] || printf '  \033[33mkept: %s commits are on no remote\033[0m' "$unpushed")"
  if [ -n "$remote" ]; then printf '  Remote   %s%s\n' "$remote" "$([ -n "$merged" ] || printf '  \033[32mkept\033[0m')"; fi
}

tell_lost() {
  local lost
  lost=$(fact lost "$1")
  if [ -n "$lost" ]; then printf '  \033[31mLost     %s\033[0m\n' "$lost"; fi
}

"$@"
