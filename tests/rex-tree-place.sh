#!/usr/bin/env bash
# The Rex tree's own place: its width, what becomes of tabs and projects that end, a machine that goes away, restarts of
# the plugin and of Rex, and the sessions a chat starts with rex-tab.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
start_servers
start_agents

# A chat on another machine starts a session from a command that has no terminal, as an agent's have none. It
# lands in the chat's project, on its machine.
cat > "$lab/asks.py" <<'PYTHON'
import os, subprocess, sys, time
folder, rex_tab, said = sys.argv[1:]
with open(said, "w") as out:
    subprocess.run([rex_tab, "helper", "--cwd", folder, "--", "sh", "-c", "echo \"in $PWD: $0\"; exec sleep 600", "two  words"],
                   stdout=out, stderr=out, stdin=subprocess.DEVNULL, start_new_session=True)
time.sleep(600)
PYTHON
new_session Connect --shell none --host devbox -- /usr/bin/env python3 "$lab/asks.py" "$worktree" "$repo/agents/.local/bin/rex-tab" "$lab/said" >/dev/null
answered() { grep -q '^block:' "$lab/said"; }
until_true answered || until_true answered || fail "no session was started for the chat: $(cat "$lab/said")"
connect_has() { [ "$(sessions_in Connect)" = "$1" ]; }
until_true connect_has 6 || fail "expected the shell, three chats, the asker and one session, not $(sessions_in Connect)"
# The machine and the Mac each know a terminal by an id of their own; the chat is told its machine's.
helper=$(cat "$lab/said")
said_so() { devbox block capture -b "$helper" | tr -d '\n' | grep -qF "eng-7284: two  words"; }
until_true said_so || fail "the session does not run the command as asked: $(devbox block capture -b "$helper")"
# An id nobody waits for, as stray output might hold, runs nothing.
# Waited for: a request of another run, or of a chat of yours, may be there for a moment.
no_request_left() { [ -z "$(ls ~/.local/state/rex-tab)" ]; }
until_true no_request_left || fail "the request was left behind"
"$repo/agents/.local/bin/rex-tab" --begin 00000000000000000000000000000000 2>/dev/null && fail "an unknown id ran something"
devbox block close "$helper" >/dev/null
until_true connect_has 5 || fail "a session the chat ended stayed, empty"

# The tree keeps its width in a window of any size, until it is dragged: then every tree has the dragged width.
wide=$(block "$connect" tree)
beside=$(here session inspect "$connect" --json | jq -er --arg tree "$wide" 'first(.windows[].layers[0].layout.split | select(.before.block_id == $tree) | .after.block_id)')
share() { here session inspect "$connect" --json | jq -er --arg tree "$wide" 'first(.windows[].layers[0].layout.split | select(.before.block_id == $tree) | .ratio)'; }
share_is() { jq -en --argjson now "$(share)" --argjson wanted "$1" '($now - $wanted) | fabs < 0.004' >/dev/null; }
drag_to() { here do -s "$connect" -e 'local _, problem = rex.session.resize_pane{ direction = "horizontal", ratio = '"$1"', before_block_id = "'"$wide"'", after_block_id = "'"$beside"'" } if problem then error(problem) end' >/dev/null; }
stays() { until_true share_is "$1" || return 1; sleep 3; share_is "$1"; }
shown "$wide" 80 40 8; shown "$beside" 120 40 8
# With the panes' edges: 41 whole columns of text in a tab of 206.
stays 0.212 || fail "44 of 206 columns, as whole ones, is a share of 0.212, not $(share)"
shown "$wide" 44 40 8; shown "$beside" 178 40 16
stays 0.11 || fail "beside a pane zoomed to twice the size, 44 columns are not a share of $(share)"
drag_to 0.15
shown "$wide" 60 40 8; shown "$beside" 170 40 16
stays 0.15 || fail "a dragged tree went back to $(share)"
# Every tab has the very same share, so the tree stays put on the way from one to the next: also one whose panes round
# to another width, one still as wide as the app's window was before, and one just opened.
other=$(block "$sidebar" tree); beside_other=$(block "$sidebar" shell)
share_in() { here session inspect "$1" --json | jq -er 'last(.windows[]).layers[0].layout.split.ratio'; }
all_alike() { [ "$(for id in $(here session list --json | jq -r '.sessions[].session_id'); do share_in "$id"; done | sort -u | wc -l)" -eq 1 ]; }
shown "$other" 59 40 8; shown "$beside_other" 338 40 8
sleep 3
until_true all_alike || fail "the trees differ in width"
stays 0.15 || fail "a tab whose panes round differently moved the tree to $(share)"
shown "$other" 30 40 8; shown "$beside_other" 170 40 8
stays 0.294 || fail "the tree did not keep its columns in a window half as wide: $(share)"
shown "$wide" 60 40 8; shown "$beside" 70 40 16
sleep 3
all_alike || fail "the trees differ in width after the app's window changed"
here do new_tab -s "$connect" >/dev/null
all_alike || fail "a new tab opened with a tree of another width: $(share_in "$connect")"
here window close -s "$connect" "$(here window list -s "$connect" --json | jq -r '.windows[-1].window_id')" >/dev/null
shown "$wide" 60 40 8; shown "$beside" 170 40 16
stays 0.15 || fail "the tree did not follow the app's window back: $(share)"
# A tree put anew in a tab nobody looks at has a size no app gave it, which says nothing of how wide the tab is.
here block close "$other" >/dev/null
has_new_tree() { other=$(block "$sidebar" tree); }
until_true has_new_tree || until_true has_new_tree || fail "a tab did not get its tree back"
stays 0.15 || fail "a tree nobody has seen changed the width of all: $(share)"
# Rex draws no pane under about 18 columns, however small its share.
narrow_or_widen() { here do tree_toggle -s "$connect" >/dev/null; }
narrow_or_widen
# At once: what was last measured tells how wide.
share_is 0.045 || { sleep 0.3; share_is 0.045; } || fail "the narrowed tree has a share of $(share)"
shown "$wide" 18 40 8; shown "$beside" 191 40 16
stays 0.045 || fail "the narrowed tree kept shrinking, to $(share)"
is_strip() { shows "Uber prov…" && hides "No project" && ! screen | grep -qF Inbox; }
until_true is_strip || fail "the narrowed tree is no strip of marks and short names"
narrow_or_widen
until_true share_is 0.15 || fail "the tree did not widen from $(share)"
shown "$wide" 60 40 8; shown "$beside" 170 40 16
stays 0.15 || fail "the widened tree did not get its dragged width back: $(share)"

# A chat's session goes with its last tab, but the project stays when it was the only one.
end_all() { local id; for id in $(here block list -s "$1" --json | jq -r '.blocks[] | select(.label == "shell") | .block_id'); do here block close "$id" >/dev/null; done; }
end_all "$sidebar"
dotfiles_has() { [ "$(sessions_in Dotfiles)" = "$1" ]; }
until_true dotfiles_has 1 || fail "a chat without a tab left stayed"
end_all "$dotfiles"
no_tabs() { [ "$(tabs "$dotfiles")" = 0 ]; }
until_true no_tabs || fail "a tab with nothing but the tree stayed"
sleep 2.5
dotfiles_has 1 || fail "the project went with its last chat"
shows Dotfiles || fail "the tree does not list the empty project"

# A machine that goes away leaves its chats listed as unreachable, and the tree working.
kill "${servers[0]}"
open_project Connect
until_true shows "devbox · unreachable" || fail "a lost machine's chats are not marked"
shows "Uber provider url" || fail "a lost machine's chat lost its title"

# The plugin starts anew with every change to it, and the panes stay.
pane=$(block "$connect" tree)
here api call server.plugin_restart '{"name":"tree"}' >/dev/null
here do -s "$connect" -e 'rex.session.set_label{ label = "Renamed" }' >/dev/null
until_true shows Renamed || until_true shows Renamed || fail "the restarted plugin does not draw"
[ "$(block "$connect" tree)" = "$pane" ] || fail "the restarted plugin replaced the tree's pane"

# After a restart Rex gives the tree's pane a plain shell; the tree comes back in its place.
kill "${servers[1]}"; wait "${servers[1]}" 2>/dev/null || true
serve here "$lab/config/init.lua"
until_true shows Dotfiles || until_true shows Dotfiles || until_true shows Dotfiles || fail "the tree did not come back after a restart"
[ "$(trees "$connect")" = 1 ] || fail "$(trees "$connect") trees in a tab after a restart"
# The app draws the panes as before, so nothing tells of a new size but the tree's.
wide=$(block "$connect" tree)
shown "$beside" 176 40 16; shown "$wide" 48 40 8
until_true share_is 0.15 || until_true share_is 0.15 || fail "after a restart the tree has a share of $(share)"
echo ok
