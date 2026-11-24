#!/usr/bin/env bash
# The account papulab's CLIProxyAPI sends new sessions to, and its 5h / 7d / Fable-week usage,
# as "pickitoo.com 47/25/52%". When Anthropic or the proxy fails, the last good line again; after a
# 429 it isn't asked again for 10 minutes, doubling up to 30, or for longer when Retry-After says so.
set -euo pipefail

PROXY=http://papulab.tail0d6b22.ts.net/v8/management
STATE=${TMPDIR:-/tmp}/cliproxy_usage
LAST=$STATE/last             # the last line a 200 gave
NOT_BEFORE=$STATE/not_before # "<epoch> <seconds waited>" since the last 429
FIRST_WAIT=600
MOST_WAIT=1800

main() {
  mkdir -p "$STATE"
  if held_off; then show_last; return; fi
  local account reply
  if ! account=$(account_in_use); then show_last; return; fi
  [ -n "$account" ] || return 0
  reply=$(usage_reply "$(jq -r .index <<<"$account")") || true
  case $(jq -r '.status_code // empty' <<<"$reply" 2>/dev/null) in
    200) remember "$(jq -r .name <<<"$account") $(numbers <<<"$reply")" ;;
    429) hold_off "$reply" ;;
  esac
  show_last
}

ask() {
  curl -sf -m 10 -H "Authorization: Bearer $(cat ~/.cli-proxy-api/management-key)" -H 'Content-Type: application/json' "$@"
}

# The highest priority Claude account free to take a session, as {index, name}.
account_in_use() {
  ask "$PROXY/credentials" | jq -c '
    [.files[] | select(.provider == "claude" and (.disabled | not) and (.quota_blocked | not) and (.cooldowns | length == 0))]
    | max_by(.priority // 0) // empty
    | {index: .auth_index, name: ((.label // .email) | split("@") | last)}'
}

# The proxy asks Anthropic with the account's own token and hands back its status, headers and body.
usage_reply() {
  local request
  request=$(jq -nc --arg index "$1" '{auth_index: $index, method: "GET", url: "https://api.anthropic.com/api/oauth/usage",
    header: {Authorization: "Bearer $TOKEN$", "anthropic-beta": "oauth-2025-04-20"}}')
  ask -X POST "$PROXY/requests/api-call" -d "$request"
}

numbers() {
  jq -r '.body | fromjson
    | "\(.five_hour.utilization // 0 | round)/\(.seven_day.utilization // 0 | round)/\([.limits[]? | select(.kind == "weekly_scoped" and .scope.model.display_name == "Fable") | .percent][0] // 0 | round)%"'
}

held_off() {
  [ -f "$NOT_BEFORE" ] && [ "$(date +%s)" -lt "$(cut -d' ' -f1 "$NOT_BEFORE")" ]
}

# A success also ends the backoff.
remember() {
  echo "$1" > "$LAST"
  rm -f "$NOT_BEFORE"
}

# Anthropic sends "Retry-After: 0" with its 429s, so it only ever lengthens the wait.
hold_off() {
  local wait=$FIRST_WAIT retry_after
  [ -f "$NOT_BEFORE" ] && wait=$(( $(cut -d' ' -f2 "$NOT_BEFORE") * 2 ))
  (( wait > MOST_WAIT )) && wait=$MOST_WAIT
  retry_after=$(jq -r '.header["Retry-After"][0] // "0" | tonumber? // 0 | floor' <<<"$1")
  (( retry_after > wait )) && wait=$retry_after
  echo "$(( $(date +%s) + wait )) $wait" > "$NOT_BEFORE"
}

show_last() {
  cat "$LAST" 2>/dev/null || true
}

main
