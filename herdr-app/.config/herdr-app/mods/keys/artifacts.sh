#!/usr/bin/env bash
# ctrl+\ a: the agents' pages (~/artifacts/<project>/, see ~/.claude/CLAUDE.md) in one fzf list,
# newest first, as the worktree picker. Type to narrow by project or name; enter opens the page
# in the browser. Runs on this computer, where the tree mod copies other machines' pages.
set -euo pipefail

main() {
  local picked
  picked=$(pages | fzf --exact --no-multi --height=100% \
    --delimiter='\t' --with-nth=2 \
    --prompt='artifacts> ' \
    --header='enter: open it · esc: close') || exit 0
  open "$(cut -f1 <<<"$picked")"
}

# path<TAB>"day  project  name" for each project's own files, newest first: a page's assets sit a
# folder deeper and are not pages.
pages() {
  find "$HOME/artifacts" -mindepth 2 -maxdepth 2 -type f ! -name '.*' -exec stat -f '%m%t%Sm%t%N' -t '%Y-%m-%d' {} + |
    sort -rn | while IFS=$'\t' read -r _ day file; do
      printf '%s\t%s  %-12s %s\n' "$file" "$day" "$(basename "$(dirname "$file")")" "$(basename "$file")"
    done
}

main
