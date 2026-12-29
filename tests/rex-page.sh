#!/usr/bin/env bash
# A page of another machine's ~/artifacts, clicked in Rex: this Mac's copy opens, fetched first when it isn't here; and the
# other machine can have nothing else opened. rex-to-nvim there names the page. With stand-ins for rsync, open and osascript.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
lab=$(mktemp -d)
trap 'rm -rf "$lab"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
mkdir -p "$lab/bin" "$lab/mac/artifacts/notes" "$lab/devbox/artifacts/notes"
stand_in() { cat > "$lab/bin/$1"; chmod +x "$lab/bin/$1"; }
stand_in open <<< $'#!/bin/sh\necho "$1" >> "$LAB/opened"'
stand_in osascript <<< $'#!/bin/sh\nfor last; do :; done; echo "$last" >> "$LAB/told"'
stand_in rsync <<'S'
#!/bin/bash
from=${*: -2:1}; cp "$LAB/devbox/${from#dev@box:}" "${*: -1}"
S
page() { rm -f "$lab/opened" "$lab/told"; env HOME="$lab/mac" LAB="$lab" PATH="$lab/bin:$PATH" bash "$repo/rex/.config/rex/tree/page.sh" devbox dev@box "$@"; }
opened() { [ "$(cat "$lab/opened" 2>/dev/null)" = "$1" ]; }

echo plan > "$lab/devbox/artifacts/notes/plan.html"
page echo notes/plan.html
opened "$lab/mac/artifacts/notes/plan.html" || fail "a page that wasn't here was not fetched and opened"
grep -q notes/plan.html "$lab/told" || fail "nothing said it is being fetched"
rm "$lab/devbox/artifacts/notes/plan.html"
page echo notes/plan.html; opened "$lab/mac/artifacts/notes/plan.html" || fail "the copy here was not opened"
page echo notes/gone.html; opened "" || fail "a page that is nowhere was opened"
grep -q gone.html "$lab/told" || fail "nothing said the page is nowhere"
touch "$lab/mac/secret.html" "$lab/mac/artifacts/run.command"
for other in ../secret.html /etc/hosts notes/../../secret.html run.command '-a.html' 'a;b.html' $'run.command\nx.html'; do
  if page echo "$other"; then fail "$other was taken for a page"; fi
  opened "" || fail "$other was opened"
done

# What rex-to-nvim there answers: only once, and only for an id.
rex_to_nvim() { env HOME="$lab/devbox" XDG_STATE_HOME="$lab/state" bash "$repo/agents/.local/bin/rex-to-nvim" "$@"; }
mkdir -p "$lab/state/rex-to-nvim"; id=$(printf 'a%.0s' $(seq 32))
printf '0 1\n%s' "$lab/devbox/artifacts/notes/plan.html" > "$lab/state/rex-to-nvim/$id"
[ "$(rex_to_nvim --page "$id")" = notes/plan.html ] || fail "rex-to-nvim did not name the page"
if rex_to_nvim --page "$id" 2>/dev/null; then fail "a request was answered twice"; fi
if rex_to_nvim --page ../rex-to-nvim 2>/dev/null; then fail "a request was found by a path"; fi
echo ok
