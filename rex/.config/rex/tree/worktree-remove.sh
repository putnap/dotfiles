# Deletes a worktree, on the machine it is on; bash -c runs its text there. After herdr-app's git-worktree mod.
#   facts FOLDER         "branch", "unpushed" (its commits on no remote), "remote" (its branch there), "merged" (its pull
#                        request did), "lost" (what goes with the folder) or "refused" with why, each a "name<TAB>value" line
#   delete FOLDER LOST   prints why it did not; a last line of "." either way. LOST: what you know will be.
PATH=$PATH:/run/current-system/sw/bin:/opt/homebrew/bin
export GH_PROMPT_DISABLED=1

facts() {
  top=$1
  read_facts || return
  printf '%s\t%s\n' branch "$branch" unpushed "$unpushed" remote "${remote_branch:+$remote/$remote_branch}" merged "$merged" lost "$(lost)" refused "$(refusal)"
}

read_facts() {
  common=$(git -C "$top" rev-parse --path-format=absolute --git-common-dir) || return
  main=${common%/.git}
  branch=$(git -C "$top" symbolic-ref --short -q HEAD)
  unpushed=$(git -C "$top" rev-list --count HEAD --not --remotes) || return
  changes=$(git --no-optional-locks -C "$top" status --porcelain) || return
  read_remote_branch
}

# Its branch on the remote, and whether its pull request merged.
read_remote_branch() {
  remote=$(git -C "$main" config --get "branch.$branch.remote" || echo origin)
  remote_branch=$(git -C "$main" config --get "branch.$branch.merge" || echo "refs/heads/$branch")
  remote_branch=${remote_branch#refs/heads/}
  git -C "$main" show-ref --verify --quiet "refs/remotes/$remote/$remote_branch" || remote_branch=
  merged=
  if [ -n "$branch" ] && [ "$(cd "$main" && gh pr view "$branch" --json state --jq .state 2>/dev/null)" = MERGED ]; then merged=yes; fi
}

lost() {
  {
    if [ -n "$changes" ]; then echo "uncommitted changes"; fi
    if [ -z "$branch" ] && [ "$unpushed" != 0 ]; then echo "$unpushed commits of no branch"; fi
    unpushed_submodules | sed 's/^/unpushed commits in /'
  } | paste -sd, - | sed 's/,/, /g'
}

# Their history goes with the worktree. The commit the parent names counts as pushed: git fetches it by its hash.
unpushed_submodules() {
  git -C "$top" submodule --quiet foreach --recursive \
    'if [ -n "$(git rev-list -n1 --all --not --remotes "$sha1")" ]; then printf "%s\n" "$displaypath"; fi' 2>/dev/null
}

has_submodules() { [ -e "$(git -C "$top" rev-parse --absolute-git-dir)/modules" ]; }

refusal() {
  local lock
  if [ "$top" = "$main" ]; then echo "This is the main checkout, not a worktree."; return; fi
  lock=$(lock_of)
  if [ "$lock" != none ] && [ -z "$(session_in "$lock")" ]; then echo "This worktree is locked${lock:+: $lock}"; fi
}

# The reason git was given for its lock, nothing when it was given none; "none" without a lock.
lock_of() {
  git -C "$main" worktree list --porcelain |
    awk -v top="worktree $top" 'BEGIN { said = "none" } /^worktree / { at = $0 == top } at && /^locked/ { said = substr($0, 8) } END { print said }'
}

# Claude Code locks a worktree it made while its session runs. Its process.
session_in() { sed -n 's/^claude session .* (pid \([0-9]*\) start [0-9]*)$/\1/p' <<<"$1"; }

delete() {
  local problem
  top=$1
  problem=$(delete_knowing "$2" 2>&1) || printf '%s\n' "${problem:-git could not delete it.}"
  echo .
}

delete_knowing() {
  local now refused
  read_facts || return
  refused=$(refusal)
  if [ -n "$refused" ]; then echo "$refused"; return 1; fi
  now=$(lost)
  if [ "$now" != "$1" ] && [ -n "$now" ]; then echo "It changed since you were asked, so it was kept: $now would be lost."; return 1; fi
  programs_stopped || { echo "Programs still run in it, so it was kept."; return 1; }
  release_ended_session || return
  # git takes one with submodules for changed.
  if [ -n "$now" ] || has_submodules; then git -C "$main" worktree remove --force "$top" || return; else git -C "$main" worktree remove "$top" || return; fi
  delete_branch
}

# Its terminals were closed a moment ago; a program that still writes would leave half a checkout.
programs_stopped() {
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    if ! folders_in_use | awk -v top="$top" '$0 == top || index($0, top "/") == 1 { found = 1 } END { exit !found }'; then return 0; fi
    sleep 1
  done
  return 1
}

folders_in_use() {
  if [ -d /proc/self ]; then for at in /proc/[0-9]*/cwd; do readlink "$at"; done 2>/dev/null; else lsof -a -d cwd -Fn 2>/dev/null | sed -n 's/^n//p'; fi
}

release_ended_session() {
  local session
  session=$(session_in "$(lock_of)")
  if [ -z "$session" ]; then return 0; fi
  if ps -p "$session" >/dev/null; then echo "A Claude session elsewhere still uses it."; return 1; fi
  git -C "$main" worktree unlock "$top"
}

# Kept while a commit of it is on no remote. -D: git never takes a squashed one for merged.
delete_branch() {
  local said
  if [ -z "$branch" ] || [ "$unpushed" != 0 ]; then return 0; fi
  git -C "$main" branch -q -D "$branch" || return
  if [ -z "$remote_branch" ] || [ -z "$merged" ]; then return 0; fi
  # GitHub may have deleted it itself.
  said=$(git -C "$main" push -q "$remote" --delete "$remote_branch" 2>&1) || grep -q "remote ref does not exist" <<<"$said" || { echo "$said"; return 1; }
}

"$@"
