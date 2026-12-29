#!/usr/bin/env bash
# Opens this Mac's copy of a page an agent left in another machine's ~/artifacts:
#   page.sh <machine> <how ssh knows it> <command that prints the page's path under ~/artifacts…>
# shelves.sh copies each machine's pages here every minute; one clicked before its minute is fetched alone.
set -euo pipefail

main() {
  local machine=$1 ssh=$2 page
  page=$("${@:3}")
  is_page "$page" || { tell "Not a page" "$machine asked to open something else."; exit 1; }
  [[ -f $HOME/artifacts/$page ]] || fetch "$machine" "$ssh" "$page" || true
  if [[ -f $HOME/artifacts/$page ]]; then open "$HOME/artifacts/$page"
  else tell "Page not found" "$machine has no ~/artifacts/$page, or ssh could not reach it."; fi
}

# The other machine says what it is, so it may only name a page under ~/artifacts.
is_page() { [[ $1 =~ ^[A-Za-z0-9_][A-Za-z0-9_./@+-]*\.html$ && /$1/ != */../* ]]; }

fetch() {
  tell "Fetching from $1…" "$3"
  mkdir -p "$(dirname "$HOME/artifacts/$3")"
  rsync -a -e 'ssh -o BatchMode=yes -o ConnectTimeout=5' "$2:artifacts/$3" "$HOME/artifacts/$3"
}

tell() {
  osascript -e 'on run {theTitle, theText}' -e 'display notification theText with title theTitle' -e 'end run' "$1" "$2"
}

main "$@"
