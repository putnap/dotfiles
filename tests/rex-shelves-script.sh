#!/usr/bin/env bash
# What the script behind the shelves of the Rex tree tells of GitHub, the accounts' proxy, gcloud, atuin and the pages, with a
# stand-in for each: nothing here reaches a network, another machine or your own files.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
lab=$(mktemp -d)
trap 'rm -rf "$lab"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
mkdir -p "$lab/bin" "$lab/home/.cli-proxy-api" "$lab/home/.config/gcloud" "$lab/devbox/.config/gcloud"
echo secret > "$lab/home/.cli-proxy-api/management-key"
shelves() { env HOME="$lab/home" PATH="$lab/bin:$PATH" LAB="$lab" bash "$repo/rex/.config/rex/tree/shelves.sh" "$@"; }
stand_in() { cat > "$lab/bin/$1"; chmod +x "$lab/bin/$1"; }
is() { [ "$1" = "$2" ] || fail "$3: $(printf '\n%s\ninstead of\n%s' "$1" "$2")"; }

# The other machine is a home of its own on this one, reached by running what ssh is given.
stand_in ssh <<'S'
#!/bin/bash
while [ "$1" = -o ]; do shift 2; done
[ "$1" = devbox ] || exit 255
shift
HOME=$LAB/devbox exec sh -c "$*"
S
stand_in rsync <<'S'
#!/bin/sh
case $* in *devbox:artifacts/*) printf 'notes/\nnotes/2026-01-02-plan.html\nnotes/data.json\n' ;; *) exit 12 ;; esac
S

stand_in gh <<'S'
#!/bin/sh
pr() { printf '{"number":%s,"title":"%s","url":"https://github.com/example/example/pull/%s","reviewDecision":%s,"comments":{"nodes":[{"author":{"login":"%s"}}]},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"%s"}}}]}}' "$1" "$2" "$1" "$3" "$4" "$5"; }
printf '{"data":{"waiting":{"nodes":[%s,%s]},"mine":{"nodes":[%s]}}}' "$(pr 1 First null linear-code SUCCESS)" "$(pr 2 Stranger null someone SUCCESS)" "$(pr 3 Third '"APPROVED"' linear-code FAILURE)"
S
is "$(shelves reviews)" "$(printf 'waiting\t1\tFirst\thttps://github.com/example/example/pull/1\t\t\nmine\t3\tThird\thttps://github.com/example/example/pull/3\tfailing\tapproved\n.')" "the reviews are wrong"

# The key is read from a file, never an argument.
stand_in curl <<'S'
#!/bin/bash
[[ "$*" != *secret* ]] || { echo "the key is in the arguments" >> "$LAB/leaked"; }
case "$*" in
  */credentials) printf '{"files":[{"provider":"claude","auth_index":"a","email":"me@one.com","priority":1,"cooldowns":[]},{"provider":"claude","auth_index":"b","email":"me@two.com","priority":5,"cooldowns":[]},{"provider":"claude","auth_index":"c","email":"me@three.com","priority":9,"disabled":true,"cooldowns":[]},{"provider":"codex","auth_index":"d","cooldowns":[]}]}' ;;
  */requests/api-call)
    case "$*" in
      *'"auth_index":"b"'*) jq -nc '{ status_code: 200, body: ({ five_hour: { utilization: 12.4, resets_at: "2026-01-02T03:00:00.123456+00:00" }, seven_day: { utilization: 70, resets_at: "2026-01-05T03:00:00+00:00" }, limits: [{ kind: "weekly_scoped", scope: { model: { display_name: "Fable" } }, percent: 90, resets_at: "2026-01-06T03:00:00Z" }] } | tojson) }' ;;
      *) echo '{"status_code":429,"body":""}' ;;
    esac ;;
  *) exit "$(cat "$LAB/offline" 2>/dev/null || echo 0)" ;;
esac
S
in_use=$(printf 'two.com\tin use\t\t12\t1767322800\t70\t1767582000\t90\t1767668400')
is "$(shelves accounts in_use)" "$in_use"$'\n.' "the account in use is wrong"
is "$(shelves accounts all)" "$(printf 'one.com\t\t\t\t\t\t\t\t\n%s\nthree.com\t\toff\t\t\t\t\t\t\n.' "$in_use")" "the accounts are wrong"
[ ! -e "$lab/leaked" ] || fail "the proxy's key showed in the process list"

# gcloud keeps its login in a file of each home; it is signed in while the file "in" is there.
stand_in gcloud <<'S'
#!/bin/sh
case $* in
  "auth print-refresh-token") cat "$HOME/refresh" 2>/dev/null ;;
  *print-access-token) [ -e "$LAB/in" ] ;;
  "config get account") echo me@example.com ;;
  "auth activate-refresh-token me@example.com") [ ! -e "$LAB/refuses" ] || exit 1; cat > "$HOME/refresh" ;;
  "auth login --update-adc") touch "$LAB/in" ;;
  *) exit 1 ;;
esac
S
echo token > "$lab/home/refresh"; echo adc > "$lab/home/.config/gcloud/application_default_credentials.json"
is "$(shelves gcloud devbox)" $'signed-out\n.' "a sign-in that ran out is not told"
echo 6 > "$lab/offline"
is "$(shelves gcloud devbox)" $'offline\n.' "no network is taken for no sign-in"
is "$(shelves sign_in)" . "signing in failed"
touch "$lab/refuses"
is "$(shelves gcloud devbox gone)" $'signed-in\ndevbox\n.' "a machine that did not take the login is not told"
[ ! -e "$lab/devbox/.config/gcloud/application_default_credentials.json" ] || fail "half a login was copied"
rm "$lab/refuses"
is "$(shelves gcloud devbox gone)" $'signed-in\n.' "the login was not copied"
[ "$(cat "$lab/devbox/refresh" "$lab/devbox/.config/gcloud/application_default_credentials.json")" = $'token\nadc' ] || fail "the login copied is another"
[ "$(stat -f %Lp "$lab/devbox/.config/gcloud/application_default_credentials.json")" = 600 ] || fail "others can read the login that was copied"

# atuin: a host, a key and threads for each home. A machine's key is a link into memory.
stand_in atuin <<'S'
#!/bin/sh
case $* in
  info) printf 'host id: host-of-%s\nkey path: %s\n' "${HOME##*/}" "$HOME/key" ;;
  status) ;;
  "threads show latest") ;;
  "threads show "*) if [ -e "$HOME/threads-$3" ]; then printf '{"updated_at":"%s"}\n' "$(cat "$HOME/threads-$3")"; fi ;;
  *) echo "$*" >> "$HOME/did" ;;
esac
S
echo key > "$lab/home/key"; ln -s "$lab/devbox/memory/key" "$lab/devbox/key"
touch "$lab/devbox/memory"
is "$(shelves sync devbox gone 2>/dev/null)" $'devbox\tkey\tits atuin key is gone from memory and couldn\'t be put back\n.' "a key that could not be put back is not told"
rm "$lab/devbox/memory"
is "$(shelves sync devbox gone)" $'devbox\trestored\thas its atuin key in memory again\n.' "the key was not put back"
[ "$(cat "$lab/devbox/memory/key")" = key ] || fail "the key put back is another"
grep -qx "sync" "$lab/devbox/did" || fail "atuin did not sync after its key came back"
is "$(shelves sync devbox)" . "a sound sync has problems"
projects="$lab/devbox/.claude/projects/-work"; mkdir -p "$projects"
for id in seen late; do printf '{"type":"assistant","timestamp":"2026-01-02T10:00:00.000Z"}\n' > "$projects/$id.jsonl"; touch -t "$(date -v-1H +%Y%m%d%H%M)" "$projects/$id.jsonl"; done
echo 2026-01-02T10:00:00Z | tee "$lab/devbox/threads-seen" "$lab/devbox/threads-late" > "$lab/home/threads-seen"
is "$(shelves sync devbox)" $'devbox\tsync\t1 of its sessions not on this Mac\n.' "a session that did not reach this Mac is not told"
rm "$lab/devbox/threads-late"
is "$(shelves sync devbox)" $'devbox\tcapture\t1 of its sessions not captured\n.' "a session not captured is not told"

is "$(shelves pages gone devbox)" $'notes/2026-01-02-plan.html\n.' "the pages copied are wrong"
echo ok
