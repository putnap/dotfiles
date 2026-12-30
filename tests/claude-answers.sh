#!/usr/bin/env bash
# Drawings in Claude's replies: the add-on's own tests, a real drawing with this machine's browser and Mermaid (agent setup
# gets both), drawn HTML that tries to run or load something, its page
# opened from here and from another machine, and a setup that gets the wrong Mermaid or no browser.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
answers=$repo/rex/.config/rex/answers
lab=$(mktemp -d)
trap 'rm -rf "$lab"' EXIT
fail() { echo "FAIL: $1"; exit 1; }

claude plugin test "$answers" > "$lab/own" 2>&1 || { cat "$lab/own"; fail "the add-on's own tests"; }

# A home with this machine's browser and Mermaid, and its own drawings.
home=$lab/home
mkdir -p "$home/Library/Caches" "$home/.cache" "$home/.local/share/claude-answers"
for browsers in Library/Caches/ms-playwright .cache/ms-playwright; do
  [[ ! -d $HOME/$browsers ]] || ln -s "$HOME/$browsers" "$home/$browsers"
done
cp "$HOME/.local/share/claude-answers/mermaid.js" "$home/.local/share/claude-answers/"
draw() { HOME=$home python3 "$answers/draw/draw.py" "$@"; }

drawing=$(printf 'flowchart LR\n  A[One]:::engine --> B[(Two)]:::data\n' | draw mermaid 900) || fail "a diagram was not drawn"
[[ $(jq .width <<< "$drawing") -gt 100 ]] || fail "the diagram has no size: $drawing"
file -b "$(jq -r .picture <<< "$drawing")" | grep '^PNG image' >/dev/null || fail "there is no picture of the diagram"
if printf 'flowchart LR\n  A[[[ -->\n' | draw mermaid 900 >/dev/null 2>&1; then fail "a broken diagram counted as drawn"; fi

drawing=$(draw html 600 <<'HTML'
<meta http-equiv="refresh" content="0;url=file:///etc/hosts"><h1 id="title">Kept</h1>
<img src="x" onerror="document.getElementById('title').textContent = 'Ran'">
<script>document.getElementById('title').textContent = 'Ran'</script>
<script nonce="ours">document.getElementById('title').textContent = 'Ran'</script>
HTML
) || fail "HTML was not drawn"
page=$(jq -r .page <<< "$drawing")
grep '<h1 id="title">Kept</h1>' "$page" >/dev/null || fail "drawn HTML ran a script"
grep "default-src 'none'" "$page" >/dev/null || fail "the page may load things"
if grep -i '<script\|<meta http-equiv="refresh"\|script-src' "$page" >/dev/null; then fail "the page may run or go somewhere"; fi

mkdir -p "$lab/bin" "$home/.local/bin"
stand_in() { cat > "$1"; chmod +x "$1"; }
stand_in "$lab/bin/open" <<< $'#!/bin/sh\necho "$1" > "$LAB/opened"'
stand_in "$lab/bin/uname" <<< $'#!/bin/sh\necho "$SYSTEM"'
stand_in "$home/.local/bin/rex-to-nvim" <<< $'#!/bin/sh\necho "$1" > "$LAB/asked"'
open_page() { env -u SSH_CONNECTION HOME="$home" LAB="$lab" SYSTEM="$1" REX_BLOCK=block:1 PATH="$lab/bin:$PATH" bash "$answers/draw/open.sh" "$page"; }
open_page Darwin
[[ $(cat "$lab/opened") == "$page" ]] || fail "the page did not open on the Mac"
open_page Linux
[[ $(cat "$lab/asked") == "$home"/artifacts/drawings/*.html ]] || fail "Rex was not asked to open another machine's page"
cmp -s "$page" "$(cat "$lab/asked")" || fail "the page is not among that machine's artifacts"
rm "$lab/bin/uname"

# A browser the machine shares counts, though the home has none.
shell_folder=$lab/shared/chromium_headless_shell-1/chrome-headless-shell-linux64
mkdir -p "$shell_folder" "$lab/bare"; touch "$shell_folder/chrome-headless-shell"
[[ $(HOME=$lab/bare PLAYWRIGHT_BROWSERS_PATH=$lab/shared python3 "$answers/draw/draw.py" --browser) == "$shell_folder/chrome-headless-shell" ]] || fail "the browser the machine shares is not found"

stand_in "$lab/bin/curl" <<< '#!/bin/sh'
setup() { env HOME="$1" PATH="$lab/bin:$PATH" bash "$answers/draw/setup.sh"; }
if setup "$lab/fresh" >/dev/null 2>&1; then fail "a wrong Mermaid was taken"; fi
[[ ! -e $lab/fresh/.local/share/claude-answers/mermaid.js ]] || fail "the wrong Mermaid was kept"
setup "$home" >/dev/null || fail "a machine with all it needs was not set up"
[[ -e $home/.local/share/claude-answers/ready ]] || fail "a machine that can draw does not say so"
REAL_PYTHON=$(command -v python3); export REAL_PYTHON
stand_in "$lab/bin/npx" <<< $'#!/bin/sh\nexit 1'
stand_in "$lab/bin/python3" <<< $'#!/bin/sh\ncase "$*" in *draw.py*) exit 1;; esac\nexec "$REAL_PYTHON" "$@"'
if setup "$home" >/dev/null 2>&1; then fail "a browser that did not arrive counted as set up"; fi
echo "Claude's drawn answers pass."
