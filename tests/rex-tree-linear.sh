#!/usr/bin/env bash
# herdr-app's Linear hub in Rex (cmd+l, ctrl+shift+l): that it signs in, shows and moves as in herdr, and that what it asks of
# the app happens in Rex: a worktree with Claude in the right project, the agent already there, words sent to the chat it was
# opened from, a worktree removed. What the hub itself does with Linear is tested in herdr-app-linear-hub.sh. Stand-ins answer
# as Linear, GitHub, the keychain and the clipboard.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
# What a pane of Rex finds, as linear/start.sh completes it: a shell of yours may have another bun first.
PATH=/usr/bin:/bin:/usr/sbin:/sbin:/run/current-system/sw/bin:/opt/homebrew/bin
command -v bun >/dev/null || { echo "skipped: bun is not installed"; exit 0; }

mkdir "$lab/herdr-app"
cp -R "$repo/herdr-app/.config/herdr-app/"{mods,themes} "$lab/herdr-app/"
patch linear/modules.js '${import.meta.dir}/../../../../herdr-app/.config/herdr-app/mods' "$lab/herdr-app/mods"

cat > "$lab/linear.js" <<'S'
import { appendFileSync, writeFileSync } from "node:fs";
const [lab] = process.argv.slice(2);
await import(lab + "/config/linear/modules.js");
const { QUERIES } = await import("mods/linear-hub/linear.js");
const tell = (file, what) => appendFileSync(lab + "/" + file, JSON.stringify(what) + "\n");
const now = new Date().toISOString();
const states = [["todo", "Todo", "unstarted"], ["progress", "In Progress", "started"], ["done", "Done", "completed"]].map(([id, name, type], position) => ({ id, name, type, color: "#f2c94c", position }));
const issue = (n, title, state) => ({ id: "id-" + n, identifier: "ENG-" + n, title, url: "https://linear.app/example/issue/ENG-" + n, priority: 2, priorityLabel: "High", branchName: `feature/eng-${n}-work`, updatedAt: now, state, assignee: { id: "me", displayName: "me", isMe: true }, team: { id: "team", key: "ENG" }, project: null });
const issues = [issue(7284, "Live orders", states[1]), issue(9, "Todo thing", states[0]), issue(10, "Another thing", states[0]), issue(11, "Third thing", states[0]), issue(12, "Fourth thing", states[0]), issue(13, "Fifth thing", states[0]), issue(14, "Sixth thing", states[0])];
issues[0].branchName = "feature/eng-7284-live-orders";
const of = (id) => issues.find((one) => one.id === id);
const move = (id, { stateId }) => Object.assign(of(id), stateId && { state: states.find((state) => state.id === stateId) });
const project = { id: "p", name: "Large project", url: "https://linear.app/example/project/p", progress: 0.5, targetDate: null, priority: 1, priorityLabel: "Urgent", status: states[1], lead: { displayName: "ann" } };
const answers = {
  myIssues: () => ({ viewer: { assignedIssues: { nodes: issues } } }),
  issue: ({ id }) => ({ issue: { ...of(id), description: `What **${of(id).identifier}** is about\x1b]0;stolen\x07\n\n| Name | Value |\n|---|---|\n| cell | \`code\` |`, labels: { nodes: [] }, attachments: { nodes: [] }, comments: { nodes: [{ id: "c", body: "Said about it", createdAt: now, user: { displayName: "ann" } }] } } }),
  savedViews: () => ({ customViews: { nodes: [] } }),
  projects: () => ({ projects: { nodes: [project] } }),
  project: () => ({ project: { ...project, description: "The project's summary", content: "" } }),
  projectIssues: () => ({ project: { issues: { nodes: [issues[3]] } } }),
  favorites: () => ({ favorites: { nodes: [] } }),
  teamStates: () => ({ team: { states: { nodes: states } } }),
  viewer: () => ({ viewer: { id: "me" } }),
  appUsers: () => ({ users: { nodes: [{ id: "bot", displayName: "pickitoobot", active: true }] } }),
  agentRuns: () => ({ agentSessions: { nodes: [] } }),
  issueOnBranch: ({ branch }) => ({ issueVcsBranchSearch: issues.find((one) => one.branchName === branch) ?? null }),
  updateIssue: ({ id, input }) => { tell("changed", { ids: [id], input }); return { issueUpdate: { issue: move(id, input) } }; },
  updateIssues: ({ ids, input }) => { tell("changed", { ids, input }); return { issueBatchUpdate: { issues: ids.map((id) => move(id, input)) } }; },
  comment: ({ input }) => { tell("comments", input); return { commentCreate: { success: true } }; },
};
const server = Bun.serve({ port: 0, async fetch(request) {
  const path = new URL(request.url).pathname;
  if (path !== "/graphql") {
    tell("grants", path + " " + new URLSearchParams(await request.text()).get("grant_type"));
    return Response.json({ access_token: "secret-access", refresh_token: "secret-refresh", expires_in: 86400 });
  }
  if (request.headers.get("authorization") !== "Bearer secret-access") return new Response("", { status: 401 });
  const { query, variables } = await request.json();
  return Response.json({ data: answers[Object.keys(QUERIES).find((name) => QUERIES[name] === query)](variables) });
} });
writeFileSync(lab + "/port", String(server.port));
S
XDG_STATE_HOME="$lab/state" bun "$lab/linear.js" "$lab" & servers+=($!)
until_true test -s "$lab/port" || fail "Linear's stand-in did not start"

api=http://localhost:$(cat "$lab/port") callback=$((20000 + $$ % 20000))
# in_the_hub FILE FROM TO: as patch, in the lab's copy of the hub's own files.
in_the_hub() { patch "../herdr-app/mods/linear-hub/$1" "$2" "$3"; }
in_the_hub linear.js https://api.linear.app "$api"
in_the_hub auth.js https://api.linear.app "$api"
in_the_hub auth.js 47822 "$callback"
in_the_hub agent.js '["claude"]' "[\"$lab/bin/claude\"]"
# The keychain: one file, written from the hex it is given.
cat > "$lab/bin/security" <<'S'
#!/bin/sh
cd "$(dirname "$0")/.."
case $1 in
  -i) sed 's/.* -X //' | xxd -r -p > keychain ;;
  delete-generic-password) rm keychain ;;
  *) cat keychain 2>/dev/null ;;
esac
S
printf '#!/bin/sh\ncat > "%s/copied"\n' "$lab" > "$lab/bin/pbcopy"
# GitHub: one open pull request, on the branch of ENG-7284's worktree. The tree's own questions go to rex-lab.sh's.
mv "$lab/bin/gh" "$lab/bin/gh-of-the-tree"
cat > "$lab/bin/gh" <<'S'
#!/bin/sh
lab=$(dirname "$0")/..
case "$*" in
  "pr merge"*) echo "$*" >> "$lab/merged" ;;
  "api graphql"*onBranch*) printf '{"data":{"onBranch":{"nodes":[%s]}}}' "$(cat "$lab/pull-request")" ;;
  "api graphql"*needs:*) printf '{"data":{"needs":{"nodes":[%s]},"reviewing":{"nodes":[]},"done":{"nodes":[]}}}' "$(cat "$lab/pull-request")" ;;
  "api graphql"*open:*) echo '{"data":{"open":{"nodes":[]},"merged":{"nodes":[]},"closed":{"nodes":[]}}}' ;;
  *) exec "$0-of-the-tree" "$@" ;;
esac
S
# ssh to devbox, which has the same disk here.
patch tree/server.lua 'ssh = host.endpoints[1]:match("^ssh://(.+)$")' 'ssh = host.label'
cat > "$lab/bin/ssh" <<'S'
#!/bin/sh
while [ "$1" = -o ]; do shift 2; done
echo "$*" >> "$(dirname "$0")/../asked-by-ssh"
shift
exec sh -c "$*"
S
chmod +x "$lab/bin/"{security,gh,pbcopy,ssh}
cat > "$lab/pull-request" <<'S'
{"number":1,"title":"Live orders ENG-7284","url":"https://github.com/example/example/pull/1","state":"OPEN","isDraft":false,"createdAt":"2026-12-01T00:00:00Z","updatedAt":"2026-12-01T00:00:00Z","additions":10,"deletions":2,"body":"What it changes. https://linear.app/example/review/pr-1","headRefName":"feature/eng-7284-live-orders","baseRefName":"main","author":{"login":"ann"},"repository":{"name":"example","nameWithOwner":"example/example"},"comments":{"nodes":[]},"reviewDecision":null,"reviewRequests":{"nodes":[]},"latestReviews":{"nodes":[]},"reviewThreads":{"nodes":[]},"commits":{"nodes":[]}}
S

# What a pane of the lab calls `rex` with; else it is the server this test was started in.
export REX_SERVER="unix://$lab/here.sock"
start_servers
shows_what_is_open() { here block capture -b "$(popup)" 2>/dev/null || true; }
trap 'status=$?; [ $status -eq 0 ] || shows_what_is_open; stop' EXIT
press_key() { here do -s "$1" "$2" >/dev/null || fail "$2 failed"; }
hides_popup() { ! asks "$1"; }
session_says() { here block capture -b "$(block "$1" shell)" | tr -d '\n' | grep -qF -- "$2"; }
new_in() { made=$(comm -13 <(echo "$known") <(ids_in "$1")); [ "$(grep -c . <<<"$made")" -eq "${2:-1}" ]; }
line_in_popup() { here block capture -b "$(popup)" | grep -nF -- "$1" | head -1 | cut -d: -f1; }
# open_hub SESSION: over its terminal, at a size an app would give it.
open_hub() {
  connect=$1
  press_key "$1" issues
  until_true popup || fail "the hub did not open"
  shown "$(popup)" 170 44
}
# on_row KEY: from the first row down to it; the preview then shows it.
on_row() {
  local i
  type_in gg
  for i in 1 2 3 4 5 6 7; do until_soon asks "What $1 is about" && return; type_in j; done
  fail "$1 was not reached"
}
until_soon() { local i; for i in 1 2 3 4; do "$@" && return; sleep 0.2; done; return 1; }

echo '{"worktree":{"setup":"echo setting up"}}' > "$lab/pickitoo/paseo.json"
garden=$(new_session Garden -c "$lab/pickitoo")
main=$(new_session Connect -c "$lab/pickitoo")
connect=$main
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 50
wolt=$(new_session Connect --shell none -c "$worktree" -- "$lab/bin/claude")
until_true grep -q eng-7284-live-orders "$lab/state/rex-tree/open.json" || fail "the hub is not told of the worktree's branch"

# Signed out, enter opens Linear's page, and its answer connects.
open_hub "$main"
until_true asks "Press Enter to sign in" || fail "it does not offer to sign in"
type_in $'\r'
until_true grep -q oauth/authorize "$lab/opened" || fail "Linear's page was not opened"
state=$(sed -n 's/.*[?&]state=\([^&]*\).*/\1/p' "$lab/opened")
connected() { curl -s "http://localhost:$callback/callback?code=abc&state=$state" | grep -qF "Linear is connected"; }
until_true connected || fail "the page does not say it is connected"
until_true asks "Todo thing" || fail "your issues are not listed"

# As in herdr: tabs with counts, groups, an issue's agent and pull request, the preview, the keys that do something here.
for part in "1 Issues  7" "2 Reviews  1" "In Progress 1" "Todo 6" "agent idle" "#1" "What ENG-7284 is about" "Said about it" "NORMAL" "go to its agent"; do
  until_true asks "$part" || fail "the hub does not show \"$part\""
done
[ "$(line_in_popup "Live orders")" -lt "$(line_in_popup "Todo thing")" ] || fail "what is in progress does not come first"
[ "$(here block call title -b "$(popup)" | jq -r .title)" != stolen ] || fail "an issue's text could set the title"
here block capture --format=vt -b "$(popup)" | grep NORMAL | grep -qF "48;2;203;166;247" || fail "the mode's dark text is not on its own purple, so Rex turns it grey"
[ "$(line_in_popup NORMAL)" -eq 44 ] || fail "the line of keys is not the popup's last"
type_in '?'; until_true asks "first / last" || fail "? does not show the keys"
type_in '?'; until_true asks "Todo thing" || fail "? does not go back"
type_in $'\r'; until_true asks "READ" || fail "enter does not read the issue"
type_in $'\x1b'; until_true asks "NORMAL" || fail "esc does not go back to the list"
type_in /; until_true asks "SEARCH" || fail "/ does not filter"
type_in "third"; until_true hides_popup "Todo thing" || fail "typing does not filter"
type_in $'\x1b'; until_true asks "Todo thing" || fail "esc does not clear the filter"
type_in 4; until_true asks "The project's summary" || fail "4 is not the projects"
type_in $'\r'; until_true asks "‹ Projects / Large project" || fail "enter does not open a project's issues"
type_in 2; until_true asks "main ← feature/eng-7284-live-orders" || fail "2 is not the reviews"
type_in 1; until_true asks "Todo thing" || fail "1 is not the issues"

# Its actions, on the second issue: status and back, a comment, copying, delegating.
on_row ENG-9
type_in c; until_true asks "Move ENG-9 to" || fail "c does not ask for the status"
type_in 3; until_true grep -qF '{"ids":["id-9"],"input":{"stateId":"done"}}' "$lab/changed" || fail "the status was not changed"
type_in u; until_true grep -qF '{"ids":["id-9"],"input":{"stateId":"todo"}}' "$lab/changed" || fail "u does not undo it"
on_row ENG-10
type_in .; until_true grep -qF '{"ids":["id-10"],"input":{"stateId":"done"}}' "$lab/changed" || fail ". does not repeat the move"
type_in u; until_true grep -qF '{"ids":["id-10"],"input":{"stateId":"todo"}}' "$lab/changed" || fail "u does not undo the repeated move"
on_row ENG-9
type_in m; until_true asks "comment:" || fail "m does not ask for a comment"
type_in "looks good"; type_in $'\r'
until_true grep -qF '{"issueId":"id-9","body":"looks good"}' "$lab/comments" || fail "the comment was not posted"
type_in y; until_true grep -qx ENG-9 "$lab/copied" || fail "y does not copy the key"
type_in d; until_true asks "Hand ENG-9 to pickitoobot?" || fail "d does not ask first"
type_in $'\r'; until_true grep -qF '"delegateId":"bot"' "$lab/changed" || fail "it was not delegated"

# w: a worktree, set up, with Claude, in the project the hub was opened from; the issue becomes In Progress.
known=$(ids_in Connect)
type_in w
until_true no_popup || until_true no_popup || fail "the hub does not close after w"
until_true new_in Connect || fail "no session in the project in focus"
until_true session_says "$made" "started with: Work on the Linear issue ENG-9: https://linear.app/example/issue/ENG-9" || fail "Claude was not told the issue"
session_says "$made" "setting up" || fail "the worktree was not set up"
git -C "$lab/pickitoo" worktree list | grep -q eng-9-work || fail "no worktree of the issue's branch"
grep -qF '{"ids":["id-9"],"input":{"stateId":"progress"}}' "$lab/changed" || fail "it did not become In Progress"
grep -qF "Said about it" "$lab/state/rex-tree/linear-hub/context/ENG-9.md" || fail "the issue was not saved for Claude"

# From the other project, over a selection: w gives each its own, there.
open_hub "$garden"
on_row ENG-10; known=$(ids_in Garden)
type_in V; type_in j; until_true asks "2 selected" || fail "V does not select"
type_in w
until_true new_in Garden 2 || until_true new_in Garden 2 || fail "two issues did not get a session each in the project in focus"

# W over a selection: one worktree, with one Claude told about them all.
open_hub "$garden"
on_row ENG-12; known=$(ids_in Garden)
type_in V; type_in j; until_true asks "2 selected" || fail "V does not select again"
type_in W
until_true new_in Garden || until_true new_in Garden || fail "W did not start one session"
until_true session_says "$made" "started with: Work on these Linear issues together" || fail "Claude was not told of the issues"
for key in ENG-12 ENG-13; do session_says "$made" "Linear issue $key: " || fail "Claude was not told of $key"; done
git -C "$lab/pickitoo" worktree list | grep -q eng-12-work || fail "no worktree of the first issue's branch"
if git -C "$lab/pickitoo" worktree list | grep -q eng-13-work; then fail "the second issue got a worktree too"; fi

# From a chat on another machine: a tells that chat, without files it can't read, and w starts Claude on that machine.
far=$(new_session Garden --shell none -c "$lab/pickitoo" --host devbox -- "$lab/bin/claude")
until_true grep -qF "$far" "$lab/state/rex-tree/open.json" || fail "the hub is not told of the chat on devbox"
open_hub "$far"
on_row ENG-14; type_in a; until_true asks "tell the agent:" || fail "a does not ask what to tell a chat on devbox"
type_in "over there"; type_in $'\r'
until_true session_says "$far" "Linear issue ENG-14: Sixth thing" || fail "the chat on devbox was not told"
session_says "$far" "over there" || fail "the chat on devbox did not get what was typed"
if session_says "$far" "are saved in"; then fail "the chat on devbox was pointed at a file of this computer"; fi
until_true no_popup || fail "the hub does not close after a to devbox"
open_hub "$far"
on_row ENG-14; known=$(ids_in Garden)
type_in w
until_true new_in Garden || until_true new_in Garden || fail "w from devbox started no session in its project"
until_true session_says "$made" "started with: Work on the Linear issue ENG-14: https://linear.app/example/issue/ENG-14" || fail "Claude on devbox was not told the issue"
machine_of() { here block list -s "$1" --json | jq -r --arg block "$(block "$1" shell)" '.blocks[] | select(.block_id == $block) | .host_id'; }
[ "$(machine_of "$made")" = "$(machine_of "$far")" ] && [ "$(machine_of "$made")" != "$(machine_of "$garden")" ] || fail "Claude was not started on devbox"
grep -qF "devbox 'git' 'worktree' 'add'" <<<"$(sed 's/cd [^&]*&& //' "$lab/asked-by-ssh")" || fail "the worktree was not made on devbox: $(tail -3 "$lab/asked-by-ssh")"

# a: what you type, and the issue, go to the chat the hub was opened from.
open_hub "$wolt"
until_true asks "What ENG-7284 is about" || fail "it does not open on the issue of the branch"
type_in a; until_true asks "tell the agent:" || fail "a does not ask what to tell"
type_in "please look"; type_in $'\r'
until_true session_says "$wolt" "please look" || fail "the chat was not told"
until_true session_says "$wolt" "Linear issue ENG-7284: Live orders" || fail "the chat was not told which issue"
until_true no_popup || fail "the hub does not close after a"

# w on one with an agent goes to it.
here window new -s "$wolt" --json >/dev/null
open_hub "$main"; until_true asks "In Progress 7" || fail "the issues are not listed again"
on_row ENG-7284
known=$(ids_in Connect)
type_in w; until_true brought "$wolt" "Chat new-" || fail "the agent at it is not gone to"
[ "$(ids_in Connect)" = "$known" ] || fail "an issue with an agent got a second session"

# The branch's issue beside the chat; q closes it.
blocks() { here block list -s "$wolt" --json | jq -r '.blocks[].block_id'; }
beside() { local id; for id in $(blocks); do here block capture -b "$id" 2>/dev/null | grep -qF "Said about it" && { pane=$id; return; }; done; return 1; }
gone() { ! blocks | grep -qx "$pane"; }
press_key "$wolt" issue_beside
until_true beside || fail "the chat's issue is not shown beside it"
here block call write '{"data":"q"}' -b "$pane" >/dev/null
until_true gone || fail "q does not close the pane"
# At once too: Rex keeps a pane whose program ended within half a second.
opened_beside() { pane=$(comm -13 <(echo "$before") <(blocks | sort)); [ -n "$pane" ]; }
for i in 1 2 3; do
  before=$(blocks | sort)
  press_key "$wolt" issue_beside
  until_true opened_beside || fail "the issue's pane does not open again"
  here block call write '{"data":"q"}' -b "$pane" >/dev/null
  until_true gone || fail "q pressed at once leaves a dead pane"
done

# M merges once said yes to, and offers to remove the worktree.
open_hub "$main"
type_in 2; until_true asks "main ← feature/eng-7284-live-orders" || fail "the pull request is not shown"
type_in M; until_true asks "Squash and merge #1" || fail "M does not ask first"
[ ! -e "$lab/merged" ] || fail "it merged without asking"
type_in $'\r'
until_true grep -qF "pr merge https://github.com/example/example/pull/1 --squash" "$lab/merged" || fail "it was not merged"
until_true asks "Delete this worktree?" || fail "it does not offer to remove the worktree"
type_in n; until_true no_popup || fail "the question does not go"
[ -d "$worktree" ] || fail "the worktree went without a yes"

# Signing out forgets the tokens.
open_hub "$main"; until_true asks "2 Reviews" || fail "the hub does not open again"
type_in :; until_true asks COMMAND || fail ": does not ask for a command"
type_in signout; type_in $'\r'
until_true test ! -e "$lab/keychain" || fail "the tokens are kept after signing out"

if grep -rqF secret- "$lab/here.log" "$lab/state" "$lab/opened"; then fail "a token was written where it can be read"; fi
if grep -q "callback failed\| failed\" error=" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
