#!/usr/bin/env bash
# The agent sessions Atuin captured on every machine, newest first, in a floating pane (past.lua), after herdr-app's
# atuin-threads mod. The answer goes to a file; closed without one, it stays empty.
#   past.sh pick ANSWER FOLDER MACHINES     "resume|fork<TAB>atuin's id<TAB>the agent's<TAB>atuin's of the machine<TAB>folder"
#   past.sh rows repository|all             what it lists, a line each: those four, then what shows
#   past.sh other_list                      what tab does, as fzf's own words
# FOLDER: the repository you are in. MACHINES: "atuin's id<TAB>name" lines of the machines known.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
# For its look. The word is for popup.sh to run, as it runs what it is given.
. "$here/popup.sh" :

pick() {
  local answer=$1 found picked key how=resume
  export FOLDER=$2 MACHINES=$3 SELF=$here/past.sh
  if ! found=$(rows repository 2>&1); then
    printf '\n  %s\n\n  any key closes this ' "$found"
    read -r -s -n 1 || true
    return
  fi
  picked=$(printf '%s\n' "$found" | sed '/^$/d' | choose --ansi --no-sort --delimiter='\t' --with-nth=5 --prompt="$(prompt_of repository)" \
    --header='enter: resume · ctrl-f: fork · tab: every folder, or this one · esc: close' \
    --expect=ctrl-f --bind='left-click:accept' --bind='tab:transform:bash "$SELF" other_list') || return 0
  key=$(sed -n 1p <<<"$picked")
  if [ "$key" = ctrl-f ]; then how=fork; fi
  printf '%s\t%s' "$how" "$(sed -n 2p <<<"$picked" | cut -f1-4)" > "$answer"
}

prompt_of() {
  if [ "$1" = all ]; then printf 'every folder> '; else printf 'in %s> ' "${FOLDER##*/}"; fi
}

other_list() {
  local other=all
  if [ "$FZF_PROMPT" = "$(prompt_of all)" ]; then other=repository; fi
  printf 'change-prompt(%s)+reload(bash "$SELF" rows %s)+first' "$(prompt_of $other)" "$other"
}

# A repository is told by its place under the home folder, which it may have on several machines. Its worktrees are in it
# or beside it, as "<repository>-<name>" (worktree.sh); many are gone by now, so git can't tell.
ROWS='
def under_home: sub("^/(Users|home)/[^/]+(?=/|$)"; "~");
def one_line: gsub("[[:cntrl:]]+"; " ") | gsub("^ +| +$"; "");
def ago: ((now - (.[0:19] + "Z" | fromdate)) / 60 | floor) as $minutes
  | if $minutes < 1 then "now" elif $minutes < 60 then "\($minutes)m" elif $minutes < 1440 then "\($minutes / 60 | floor)h"
    else "\($minutes / 1440 | floor)d" end;
def title: [.title, .preview, "(untitled)" | strings | one_line | select(. != "")][0][0:100];
($machines | split("\n") | map(split("\t") | select(length == 2) | { (.[0]): .[1] }) | add // {}) as $name_of
| ($folder | under_home) as $repository
| .[] | ((.cwd // "") | one_line | under_home) as $place
| select($list == "all" or $place == $repository or ($place | startswith($repository + "/") or startswith($repository + "-")))
| [$name_of[.host], $place, .harness, .model, "\(.message_count) messages" | strings | select(. != "")] as $about
| [.atuin_id, .session_id, .host, (.cwd // "" | one_line),
   "\u001b[38;5;244m\("   " + (.updated_at | ago) | .[-4:])\u001b[0m  \(title)  \u001b[38;5;244m\($about | join(" · "))\u001b[0m"]
| join("\t")'

# A subagent's session resumes as its parent's, so only those are listed.
rows() {
  atuin threads list --exclude-subagents --style json | jq -r --arg list "$1" --arg folder "$FOLDER" --arg machines "$MACHINES" "$ROWS"
}

"$@"
