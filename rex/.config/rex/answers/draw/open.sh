#!/usr/bin/env bash
# Opens a drawing's page in the browser: open.sh PAGE. On another machine than the Mac it becomes one of its artifacts,
# which reach the Mac's browser through Rex.
set -euo pipefail
if [[ $(uname) == Darwin && -z ${SSH_CONNECTION:-} ]]; then exec open "$1"; fi
page=$HOME/artifacts/drawings/$(date +%Y-%m-%d)-$(basename "$1")
mkdir -p "$(dirname "$page")"
cp "$1" "$page"
if [[ -n ${REX_BLOCK:-} ]]; then exec "$HOME/.local/bin/rex-to-nvim" "$page"; fi
echo "Saved as $page"
