#!/usr/bin/env bash
# Gets what draw.py draws with, where it is missing: Mermaid, and a small browser without windows. Once a diagram can be
# drawn it says so in the file "ready", without which Claude is not told of drawings (hooks/drawing.tsx).
# Agent setup runs it (agents/.config/agent-setup/apply.sh). A failed download fails, to be tried again.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd -P)
DATA=$HOME/.local/share/claude-answers
MERMAID=$DATA/mermaid.js
MERMAID_VERSION=11.17.2
MERMAID_SHA256=581ed7d74bd9048d0e3a91363927d72ef22942d7722546b27f7cc29e35390eb8
PLAYWRIGHT_VERSION=1.66.1

main() {
  mkdir -p "$DATA"
  is_mermaid "$MERMAID" || get_mermaid
  has_browser || get_browser
  if can_draw; then touch "$DATA/ready"; else explain; fi
}

get_mermaid() {
  local got
  echo "get Mermaid $MERMAID_VERSION, for diagrams in Claude's replies"
  got=$(mktemp "$DATA/.mermaid.XXXXXX")
  curl -fsSL --max-time 60 -o "$got" "https://cdn.jsdelivr.net/npm/mermaid@$MERMAID_VERSION/dist/mermaid.min.js"
  is_mermaid "$got" || { rm "$got"; echo "Mermaid is not the one expected." >&2; exit 1; }
  mv "$got" "$MERMAID"
}

is_mermaid() {
  [[ -f $1 && $(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1") == "$MERMAID_SHA256" ]]
}

has_browser() { python3 "$HERE/draw.py" --browser >/dev/null 2>&1; }

get_browser() {
  command -v npx >/dev/null || return 0
  echo "get a browser, for diagrams in Claude's replies"
  npx --yes "playwright@$PLAYWRIGHT_VERSION" install chromium-headless-shell
}

can_draw() { printf 'flowchart LR\n  Claude --> Diagram\n' | python3 "$HERE/draw.py" mermaid 900 >/dev/null 2>&1; }

explain() {
  rm -f "$DATA/ready"
  echo "Diagrams in Claude's replies stay text here."
  if ! has_browser; then echo "Drawing needs a browser, and getting one needs npx."
  elif [[ $(uname) == Linux ]]; then echo "The browser may miss libraries: sudo npx playwright@$PLAYWRIGHT_VERSION install-deps chromium-headless-shell"; fi
}

main
