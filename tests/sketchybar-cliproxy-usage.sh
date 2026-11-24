#!/usr/bin/env bash
# sketchybar's cliproxy item shows the account in use and its usage, asked through papulab's
# CLIProxyAPI. Runs the helper with curl stubbed: a failure shows the last good numbers, and a
# 429 holds Anthropic off for 10 minutes, doubling, or for as long as Retry-After says.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
helper=$dotfiles/sketchybar/.config/sketchybar/helpers/cliproxy_usage.sh
scratch=$(mktemp -d /tmp/sketchybar-cliproxy.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

mkdir -p "$scratch/home/.cli-proxy-api" "$scratch/bin" "$scratch/tmp"
echo "mgmt-key" > "$scratch/home/.cli-proxy-api/management-key"
# The stub answers /credentials from credentials.json and the usage call from reply.json,
# logging each usage call; a "down" file makes the proxy unreachable.
cat > "$scratch/bin/curl" <<STUB
#!/usr/bin/env bash
[ -f "$scratch/down" ] && exit 7
case "\${*: -1}" in
  */credentials) cat "$scratch/credentials.json" ;;
  *) echo usage >> "$scratch/calls"; cat "$scratch/reply.json" ;;
esac
STUB
chmod +x "$scratch/bin/curl"
echo '{"files": [{"provider": "claude", "label": "paulius.putna@pickitoo.com", "auth_index": "w", "disabled": false, "quota_blocked": false, "cooldowns": []}]}' > "$scratch/credentials.json"

run() { HOME="$scratch/home" TMPDIR="$scratch/tmp" PATH="$scratch/bin:$PATH" bash "$helper"; }
usage_calls() { wc -l < "$scratch/calls" 2>/dev/null | tr -d ' ' || echo 0; }
reply() { jq -nc --argjson status "$1" --arg retry "$2" --arg body "$3" '{status_code: $status, header: (if $retry == "" then {} else {"Retry-After": [$retry]} end), body: $body}' > "$scratch/reply.json"; }
waited() { cut -d' ' -f2 "$scratch/tmp/cliproxy_usage/not_before"; }
expire_wait() { echo "0 $(waited)" > "$scratch/tmp/cliproxy_usage/not_before"; }
expect() { [ "$1" = "$2" ] || { echo "FAIL: $3: expected '$2', got '$1'" >&2; exit 1; }; }

good='{"five_hour": {"utilization": 47.4}, "seven_day": {"utilization": 25}, "limits": [{"kind": "weekly_scoped", "percent": 52, "scope": {"model": {"display_name": "Fable"}}}]}'

reply 200 "" "$good"
expect "$(run)" "pickitoo.com 47/25/52%" "a 200 shows the numbers"

reply 429 0 ""
expect "$(run)" "pickitoo.com 47/25/52%" "a 429 shows the last good numbers"
expect "$(waited)" 600 "the first 429 holds off 10 minutes, Retry-After: 0 notwithstanding"
expect "$(run)" "pickitoo.com 47/25/52%" "held off, the last good numbers"
expect "$(usage_calls)" 2 "held off, Anthropic isn't asked"

expire_wait
run > /dev/null
expect "$(waited)" 1200 "the next 429 doubles the wait"
expire_wait; run > /dev/null; expire_wait; run > /dev/null
expect "$(waited)" 1800 "the wait stops at 30 minutes"

expire_wait
reply 429 3600 ""
run > /dev/null
expect "$(waited)" 3600 "a longer Retry-After is kept to"

expire_wait
reply 500 "" ""
expect "$(run)" "pickitoo.com 47/25/52%" "another failure shows the last good numbers"

reply 200 "" '{"five_hour": {"utilization": 10}, "seven_day": {"utilization": 20}}'
expect "$(run)" "pickitoo.com 10/20/0%" "a 200 replaces the numbers"
[ ! -f "$scratch/tmp/cliproxy_usage/not_before" ] || { echo "FAIL: a 200 ends the backoff" >&2; exit 1; }

touch "$scratch/down"
expect "$(run)" "pickitoo.com 10/20/0%" "an unreachable proxy shows the last good numbers"

echo "sketchybar cliproxy usage tests passed: a failure shows the last good numbers, a 429 holds off 10 minutes doubling to 30 or as long as Retry-After says, a 200 ends it"
