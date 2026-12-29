#!/usr/bin/env bash
# Past sessions in Rex: Atuin's are listed newest first, this repository's or all; one goes on in the project of the chat in
# focus, on the machine and in the folder it ran in, or as a fork; and one that runs already is gone to. Atuin is a stand-in.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"

patch tree/server.lua 'host.endpoints[1]:match("^ssh://(.+)$")' host.label
patch tree/past.lua '"atuin info' "\"$lab/bin/atuin info"
patch tree/past.lua '{ "atuin",' "{ \"$lab/bin/atuin\","
cat > "$lab/bin/ssh" <<'SSH'
#!/bin/sh
case "$*" in *" devbox "*) ;; *) exit 255 ;; esac
for last; do :; done
ATUIN_MACHINE=b0b exec sh -c "$last"
SSH
# It resumes in its own folder or, without that, where it is.
cat > "$lab/bin/atuin" <<ATUIN
#!/bin/bash
case "\$1 \$2" in
  "info ") echo "host id: \${ATUIN_MACHINE:-a0a}" ;;
  "threads list") [ ! -e "$lab/broken" ] || { echo "the daemon is away" >&2; exit 1; }; cat "$lab/threads.json" ;;
  "threads resume") exec "$lab/bin/claude" --resume "\${3#thread-}" \${4:+--fork-session} ;;
esac
ATUIN
chmod +x "$lab/bin/"{ssh,atuin}
home=$(cd "$lab" && pwd -P)
minutes_ago() { date -u -v "-$1M" +%Y-%m-%dT%H:%M:%S.123+00:00; }
# thread SESSION MACHINE FOLDER MINUTES TITLE
thread() {
  jq -n --arg session "$1" --arg host "$2" --arg cwd "$3" --arg at "$(minutes_ago "$4")" --arg title "$5" \
    '{harness: "claude-code", session_id: $session, atuin_id: "thread-\($session)", host: $host, cwd: $cwd, model: "opus", updated_at: $at, message_count: 7,
      title: (if $title == "" then null else $title end), preview: "Asked first\nand more"}'
}
{
  thread orders b0b "$home/pickitoo/.claude/worktrees/eng-7284" 5 "Live orders"
  thread lead a0a "$home/pickitoo" 130 "The lead"
  thread beside a0a "$home/pickitoo-gone" 3000 "Beside it"
  thread seeds c0c "$home/found" 4000 ""
} | jq -s . > "$lab/threads.json"
start_servers

press_well() { here do -s "$1" "${@:2}" >/dev/null || fail "$2 failed"; }
says() { here block capture -b "$(block "$1" shell)" | tr -d '\n' | grep -qF -- "$2"; }
listed() { here block capture -b "$(popup)" | grep -nF -- "$1" | head -1 | cut -d: -f1; }
lacks() { ! asks "$1"; }
machine_of() { here do -s "$1" --json -e 'for _, b in ipairs(rex.session.list_blocks{ session_id = "'"$1"'" }.blocks) do if b.label == "shell" then return b.host or "here" end end' | jq -r .; }
new_in_connect() { made=$(comm -13 <(echo "$known") <(ids_in Connect)); [ -n "$made" ]; }
open_past() { press_well "$connect" past_sessions; until_true asks "in pickitoo>" || fail "the popup did not open"; }
type_and() { type_in "$1"; until_true asks " 1/" || fail "$1 is not one of those offered"; type_in "$2"; until_true no_popup || fail "the popup stayed"; }
came() { until_true new_in_connect || fail "no session of the project for $1"; until_true says "$made" "$2" || fail "$1 is not what goes on: $(here block capture -b "$(block "$made" shell)")"; }

garden=$(new_session Garden --shell none -c "$lab" -- "$lab/bin/claude" --resume lead)
connect=$(new_session Connect -c "$lab/pickitoo")
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 50
# Until git has told which repository this is.
until_true shows "pickitoo" || until_true shows "pickitoo" || true
sleep 2

# This repository's, its worktrees' too, newest first; tab shows all and goes back.
open_past
until_true asks "Live orders" || fail "a session of a worktree is not listed"
until_true asks "Beside it" || fail "a session of a worktree beside the repository is not listed"
lacks "Asked first" || fail "another folder's session is listed"
[ "$(listed "Live orders")" -lt "$(listed "The lead")" ] || fail "the newest is not first"
asks "5m" && asks "2h" && asks "2d" && asks devbox || fail "when and where they ran is not told: $(here block capture -b "$(popup)")"
type_in $'\t'
until_true asks "Asked first and more" || fail "tab does not list every folder's"
type_in $'\t'
until_true lacks "Asked first" || fail "tab does not go back to this repository's"

# One that ran on devbox goes on there, in its folder, in this project.
known=$(ids_in Connect)
type_and "Live orders" $'\r'
came "the session resumed" "started with: --resume orders"
until_true says "$made" "eng-7284" || fail "it is not in its folder"
machine_of "$made" | grep -q ^host: || fail "it does not run where it ran"

# A fork is a chat of its own, also of a session that runs.
known=$(ids_in Connect)
open_past; type_and "The lead" $'\x06'
came "the fork" "started with: --resume lead --fork-session"
[ "$(machine_of "$made")" = here ] || fail "the fork is on another machine"

# One that runs in Rex is gone to, not started twice.
here window new -s "$garden" --json >/dev/null
known=$(ids_in Connect)
open_past; type_and "The lead" $'\r'
until_true brought "$garden" "Chat lead" || fail "the session that runs was not gone to"
[ "$(ids_in Connect)" = "$known" ] || fail "a session that runs was started twice"

# From a machine Rex doesn't know, one goes on where you are.
open_past; type_in $'\t'; until_true asks "every folder>" || fail "no list of every folder"
type_and "Asked first" $'\r'
came "the unknown machine's session" "started with: --resume seeds"
[ "$(machine_of "$made")" = here ] || fail "it is not where you are"

# Closed, nothing starts; and it says so when Atuin fails.
known=$(ids_in Connect)
open_past; type_in $'\e'; until_true no_popup || fail "esc does not close it"
touch "$lab/broken"; press_well "$connect" past_sessions
until_true asks "the daemon is away" || fail "atuin's error is not shown"
type_in x; until_true no_popup || fail "the error did not close"
[ "$(ids_in Connect)" = "$known" ] || fail "something started without a pick"
if grep -q "callback failed" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
