#!/usr/bin/env bash
# What the tree's buttons and menus ask, in a floating pane (popup.lua), after herdr-app's new-chat.sh. The answer goes to a
# file; closed without one, it stays empty.
#   popup.sh chat ANSWER TITLE MACHINES USED     "machine<TAB>folder": a machine, then a folder on it
#   popup.sh name ANSWER TITLE VALUE             a name, to edit from the one it has
#   popup.sh menu ANSWER ITEMS                   the number of the item picked, of the "number<TAB>label" lines
#   popup.sh go_to ANSWER ITEMS                  the same, of "number<TAB>title<TAB>where" lines, by what is typed
#   popup.sh allow ANSWER TITLE FOLDER WORD...   yes or no: whether a chat may run this command
#   popup.sh artifacts                           nothing: it opens the page picked
# MACHINES: "name<TAB>how ssh knows it" lines, nothing for this computer. USED: "machine<TAB>folder" lines. Both have
# the one you are in first.
set -euo pipefail
PATH=$PATH:/run/current-system/sw/bin:/opt/homebrew/bin

# The repositories found on each machine last time, offered while it is searched again.
FOUND_DIR=${XDG_CACHE_HOME:-$HOME/.cache}/rex-tree
# Every main checkout under the machine's home; hidden folders, Library and node_modules aren't searched.
FIND_REPOS='find "$HOME" -maxdepth 5 \( -name Library -o -name node_modules -o \( -name ".*" ! -name .git \) \) -prune -o -type d -name .git -print -prune 2>/dev/null | sed "s#/\.git\$##"'

chat() {
  answer=$1 title=$2 machines=$3 used=$4
  local machine folder
  machine=$(pick_machine) || return 0
  folder=$(pick_folder "$machine") || return 0
  printf '%s\t%s' "$machine" "$folder" > "$answer"
}

# Nothing to pick from: what is typed counts, which fzf calls no match.
name() {
  local typed status=0
  typed=$(choose --print-query --query="$3" --prompt='Name: ' --header="$2 · enter: save · esc: close" --no-info </dev/null) || status=$?
  if [ "$status" -eq 1 ]; then printf '%s' "$typed" > "$1"; fi
}

menu() {
  local picked
  picked=$(choose --delimiter='\t' --with-nth=2 --no-input --no-info --bind='j:down,k:up,left-click:accept' <<<"$2") || return 0
  cut -f1 <<<"$picked" | tr -d '\n' > "$1"
}

go_to() {
  local picked
  picked=$(awk -F'\t' '{ printf "%s\t%s  \033[38;5;244m%s\033[0m\n", $1, $2, $3 }' <<<"$2" |
    choose --ansi --delimiter='\t' --with-nth=2 --prompt='Go to: ' --no-info --bind='left-click:accept') || return 0
  cut -f1 <<<"$picked" | tr -d '\n' > "$1"
}

# No comes first and no letter picks, as you may be typing to the chat when this opens.
allow() {
  local answer=$1 title=$2 folder=$3 asked picked
  shift 3
  asked=$(printf 'in %s\n\n' "${folder:-the home folder}"; printf '%s ' "$@")
  notify "$title" "$*"
  picked=$(printf 'No\nYes, run it\n' | ASKED=$(visible <<<"$asked") choose --no-input --no-info --header="$(visible <<<"$title")" \
    --bind='left-click:accept' --preview='printf "%s\n" "$ASKED"' --preview-window=down,80%,wrap) || picked=No
  if [ "$picked" = No ]; then printf no > "$answer"; else printf yes > "$answer"; fi
}

# A notification of Rex's: a click on it goes to the pane that sent it, which none of macOS's own does. A ";" ends its title.
notify() { printf '\033]777;notify;%s;%s\033\\' "$(printf %s "$1" | visible | tr '\n;' ' ,')" "$(printf %s "${2:0:200}" | visible | tr '\n' ' ')"; }

# Control characters could hide a part of what is asked.
visible() { LC_ALL=C tr '\000-\010\013-\037\177' '?'; }

# Those in a project's own folder; what a page needs sits a folder deeper.
artifacts() {
  local picked
  picked=$(cd "$HOME/artifacts" && find . -mindepth 2 -maxdepth 2 -type f ! -name '.*' -exec stat -f '%m%t%Sm  %N' -t '%Y-%m-%d' {} + |
    sort -rn | cut -f2 | sed 's#  \./#  #' | choose --prompt='pages> ' --header='enter: open it · esc: close') || return 0
  open "$HOME/artifacts/${picked#*  }"
}

pick_machine() {
  cut -f1 <<<"$machines" | choose --prompt="$title · machine> " --header='enter: pick · esc: close'
}

# "name<TAB>folder" rows; prints the folder. fzf reads them through a process substitution, which bash doesn't wait
# for, so a pick counts while the machine is still searched. awk hands on each row at once.
pick_folder() {
  local picked
  picked=$(choose --delimiter='\t' --with-nth=1,2 --prompt="$title · $1> " --header='enter: start here · esc: close' \
    < <(folders "$1" | awk -F'\t' '!seen[$2]++ { print; fflush() }')) || return 1
  cut -f2 <<<"$picked"
}

# Catppuccin Mocha, as the tree (look.lua).
COLORS='bg+:#313244,fg+:#cdd6f4,gutter:-1,pointer:#89b4fa,prompt:#89b4fa,hl:#89b4fa,hl+:#89b4fa,header:#6c7086,info:#6c7086,separator:#45475a'

choose() {
  fzf --exact --no-multi --height=100% --layout=reverse --color="$COLORS" "$@"
}

# The ones in use there, those found last time, then those found now, kept for next time.
folders() {
  local found=$FOUND_DIR/repositories-$1
  awk -F'\t' -v machine="$1" '$1 == machine { print $2 }' <<<"$used" | named
  cat "$found" 2>/dev/null || true
  mkdir -p "$FOUND_DIR"
  search "$1" | named > "$found.part" && mv "$found.part" "$found"
  cat "$found" 2>/dev/null || true
}

search() {
  local ssh
  ssh=$(awk -F'\t' -v machine="$1" '$1 == machine { print $2 }' <<<"$machines")
  if [ -n "$ssh" ]; then ssh -o BatchMode=yes -o ConnectTimeout=5 "$ssh" "$FIND_REPOS"; else sh -c "$FIND_REPOS"; fi
}

named() {
  while read -r folder; do
    if [ -n "$folder" ]; then printf '%s\t%s\n' "${folder##*/}" "$folder"; fi
  done
}

"$@"
