#!/usr/bin/env bash
# What the shelves at the foot of the tree tell, asked on this Mac: tab-separated lines, then a last line of "." when
# all is told (shelves.lua). After herdr-app's reviews.js, accounts.js, gcloud.js, atuin-sync.js and artifacts.js.
#   shelves.sh reviews                "waiting" or "mine", number, title, address, "failing", "approved"
#   shelves.sh accounts all|in_use    name, "in use", trouble, then percent and reset of 5 hours, the week, Fable's week
#   shelves.sh gcloud SSH...          "signed-in", "signed-out" or "offline"; then each machine this Mac's login could not be
#                                     copied to
#   shelves.sh sync SSH...            machine, kind, what is wrong; "restored" of a machine whose key was put back
#   shelves.sh pages SSH...           each page copied here from another machine
#   shelves.sh sign_in                does it, answering nothing
# Fails without the last line when it can't tell, so that a blip changes nothing.
set -euo pipefail
PATH=$PATH:/run/current-system/sw/bin:/opt/homebrew/bin

remote() { ssh -o BatchMode=yes -o ConnectTimeout=5 "$@"; }

REVIEWS='query {
  waiting: search(query: "is:pr is:open review-requested:@me", type: ISSUE, first: 50) { ...found }
  mine: search(query: "is:pr is:open author:@me", type: ISSUE, first: 50) { ...found }
}
fragment found on SearchResultItemConnection { nodes { ... on PullRequest {
  number title url reviewDecision
  comments(first: 5) { nodes { author { login } } }
  commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
} } }'

# Those Linear follows, as it comments on them.
reviews() {
  gh api graphql -f "query=$REVIEWS" | jq -r '.data | to_entries[] | .key as $list | .value.nodes[]
    | select(any(.comments.nodes[]; .author.login == "linear-code"))
    | [$list, .number, .title, .url,
       (if .commits.nodes[0].commit.statusCheckRollup.state | IN("FAILURE", "ERROR") then "failing" else "" end),
       (if .reviewDecision == "APPROVED" then "approved" else "" end)] | @tsv'
}

# The Claude accounts behind papulab's CLIProxyAPI.
PROXY=http://papulab.tail0d6b22.ts.net

# management METHOD PATH [BODY]. The key goes in by a file, as arguments show in the process list.
management() {
  curl -sf -m 20 -X "$1" -H "Content-Type: application/json" -H @<(printf 'Authorization: Bearer %s' "$(cat "$HOME/.cli-proxy-api/management-key")") \
    ${3:+--data "$3"} "$PROXY/v8/management$2"
}

accounts() {
  management GET /credentials | jq -c '
    def trouble: if .disabled then "off" elif .quota_blocked then "blocked" elif (.cooldowns | length) > 0 then "cooling" else "" end;
    [.files[] | select(.provider == "claude")]
    | ([.[] | select(trouble == "")] | sort_by(-(.priority // 0 | tonumber)) | .[0].auth_index) as $in_use
    | .[] | { index: .auth_index, name: (.label // .email // .name | sub("^.*@"; "")), in_use: (.auth_index == $in_use), trouble: trouble }' |
    while read -r account; do
      if [ "$1" = all ] || [ "$(jq .in_use <<<"$account")" = true ]; then usage "$account"; fi
    done
}

# The proxy asks Anthropic with the account's own token.
usage() {
  local ask
  ask=$(jq -c '{ auth_index: .index, method: "GET", url: "https://api.anthropic.com/api/oauth/usage",
    header: { Authorization: "Bearer $TOKEN$", "anthropic-beta": "oauth-2025-04-20" } }' <<<"$1")
  { management POST /requests/api-call "$ask" || echo '{}'; } | jq -r --argjson account "$1" '
    (if .status_code == 200 then .body | fromjson else {} end) as $usage
    | ([$usage.limits[]? | select(.kind == "weekly_scoped" and .scope.model.display_name == "Fable")][0]) as $fable
    | def spent($percent; $resets): (if $percent == null then "" else ($percent | round) end), ($resets // "" | if . == "" then . else sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601 end);
      [$account.name, (if $account.in_use then "in use" else "" end), $account.trouble,
       spent($usage.five_hour.utilization; $usage.five_hour.resets_at), spent($usage.seven_day.utilization; $usage.seven_day.resets_at),
       spent($fable.percent; $fable.resets_at)] | @tsv'
}

# One line that is the same on two machines only when both of gcloud's logins are.
FINGERPRINT='{ gcloud auth print-refresh-token; cat "$HOME/.config/gcloud/application_default_credentials.json"; } 2>/dev/null | { sha256sum || shasum -a 256; } 2>/dev/null | cut -c1-64'

fingerprint_on() { remote "$1" "sh -lc '${FINGERPRINT//\'/\'\\\'\'}'"; }

gcloud_login() {
  local here there machine
  if ! { gcloud auth print-access-token && gcloud auth application-default print-access-token; } >/dev/null 2>&1; then
    # gcloud fails the same way without a network.
    if curl -s -m 5 -o /dev/null https://oauth2.googleapis.com/; then echo signed-out; else echo offline; fi
    return
  fi
  echo signed-in
  here=$(sh -c "$FINGERPRINT")
  for machine; do
    there=$(fingerprint_on "$machine") || continue
    if [ "$there" = "$here" ]; then continue; fi
    copy_login "$machine" || true
    if [ "$(fingerprint_on "$machine")" != "$here" ]; then echo "$machine"; fi
  done
}

sign_in() { command gcloud auth login --update-adc >/dev/null 2>&1; }

# As `gcloud auth login --update-adc` there would. The token travels on stdin.
copy_login() {
  local account folder=.config/gcloud
  account=$(command gcloud config get account 2>/dev/null)
  command gcloud auth print-refresh-token 2>/dev/null | remote "$1" "sh -lc 'gcloud auth activate-refresh-token $account'" >/dev/null 2>&1 || return 1
  remote "$1" "umask 077; mkdir -p ~/$folder && cat > ~/$folder/adc.new && mv ~/$folder/adc.new ~/$folder/application_default_credentials.json" < "$HOME/$folder/application_default_credentials.json"
}

# Atuin's own last message of a session, and its transcript's; atuin captures only these four kinds of lines.
THREAD_AT='thread_at() { atuin threads show "$1" --style ndjson 2>/dev/null | head -n 1 | grep -o "\"updated_at\":\"[^\"]*\"" | cut -d "\"" -f 4; }'
# "host", "key" with its state, "sum", "login" lines, then a "session" for each of the last day quiet for half an hour, by when any
# copy of it has long arrived: its id, its transcript's last message, atuin's.
PROBE=$THREAD_AT'
last_message_at() { tail -n 500 "$1" | grep -E "\"type\":\"(user|assistant|attachment|system)\"" | grep -o "\"timestamp\":\"[^\"]*\"" | tail -1 | cut -d "\"" -f 4; }
info=$(atuin info 2>/dev/null)
key=$(printf "%s\n" "$info" | sed -n "s/^key path: //p")
echo "host $(printf "%s\n" "$info" | sed -n "s/^host id: //p")"
if [ -e "$key" ]; then echo "key there"; elif [ -L "$key" ]; then echo "key missing"; else echo "key none"; fi
if [ -e "$key" ]; then echo "sum $({ sha256sum || shasum -a 256; } < "$key" 2>/dev/null | cut -c1-64)"; fi
if atuin status >/dev/null 2>&1; then echo "login yes"; fi
# Right after its daemon starts atuin fails every lookup, which would read as no session being captured.
atuin threads show latest >/dev/null 2>&1 || exit 0
find "$HOME"/.claude/projects -mindepth 2 -maxdepth 2 -name "*.jsonl" -mmin -1440 -mmin +30 2>/dev/null | head -n 10 |
  while read -r file; do
    id=$(basename "$file" .jsonl)
    echo "session $id $(last_message_at "$file") $(thread_at "$id")"
  done'

field() { sed -n "s/^$1 //p" <<<"$2"; }

probe_on() { remote "$1" sh -l -s <<<"$PROBE"; }

sync() {
  local here there machine
  here=$(sh -c "$PROBE")
  if [ -z "$(field host "$here")" ]; then printf 'this Mac\tatuin\tatuin doesn'\''t answer\n'; return; fi
  problems_of "this Mac" "$here" "$here"
  for machine; do
    there=$(probe_on "$machine") || continue
    if [ "$(field key "$there")" = missing ]; then
      restore_key "$machine" || true
      there=$(probe_on "$machine") || continue
      if [ "$(field key "$there")" = there ]; then printf '%s\trestored\thas its atuin key in memory again\n' "$machine"; fi
    fi
    problems_of "$machine" "$there" "$here"
  done
}

# problems_of MACHINE ITS_REPORT THIS_MACS: in the order a person fixes them.
problems_of() {
  local problem=""
  if [ -z "$(field host "$2")" ]; then problem="atuin	atuin doesn't answer"
  elif [ "$(field key "$2")" = missing ]; then problem="key	its atuin key is gone from memory and couldn't be put back"
  elif [ "$(field key "$2")" = none ]; then problem="login	atuin has no key"
  elif [ "$(field sum "$2")" != "$(field sum "$3")" ]; then problem="login	its atuin key isn't this account's"
  elif [ -z "$(field login "$2")" ]; then problem="login	atuin isn't logged in"
  fi
  if [ -n "$problem" ]; then printf '%s\t%s\n' "$1" "$problem"; return; fi
  behind "$1" "$(field session "$2")"
}

# A copy is behind when it lacks a session or misses its last minute: atuin's on the machine, else this Mac's.
behind() {
  local id at captured_at here_at uncaptured=0 unsynced=0
  eval "$THREAD_AT"
  while read -r id at captured_at; do
    if [ -z "$at" ]; then continue; fi
    here_at=$(thread_at "$id" || true)
    if is_behind "$captured_at" "$at"; then uncaptured=$((uncaptured + 1))
    elif is_behind "$here_at" "$captured_at"; then unsynced=$((unsynced + 1)); fi
  done <<<"$2"
  if [ $uncaptured -gt 0 ]; then printf '%s\tcapture\t%s of its sessions not captured\n' "$1" $uncaptured; fi
  if [ $unsynced -gt 0 ]; then printf '%s\tsync\t%s of its sessions not on this Mac\n' "$1" $unsynced; fi
}

is_behind() { [ -z "$1" ] || [ $(($(seconds "$1") + 60)) -lt "$(seconds "$2")" ]; }

seconds() { date -j -u -f '%Y-%m-%dT%H:%M:%S' "${1:0:19}" +%s; }

# This Mac's key, written where the machine's link to it points; then what the gap missed, from the transcripts.
restore_key() {
  local key
  key=$(atuin info | sed -n 's/^key path: //p')
  remote "$1" 'sh -lc '\''umask 077; target=$(readlink "$(atuin info | sed -n "s/^key path: //p")"); mkdir -p "$(dirname "$target")"; cat > "$target"'\''' < "$key"
  remote "$1" 'sh -lc "atuin daemon restart; atuin threads import; atuin sync"' >/dev/null 2>&1
}

# Agents' pages made on another machine, for them to open here; a page this Mac has newer stays.
pages() {
  local machine
  for machine; do
    { rsync -au --out-format=%n -e 'ssh -o BatchMode=yes -o ConnectTimeout=5' "$machine:artifacts/" "$HOME/artifacts/" 2>/dev/null || true; } | grep '\.html$' || true
  done
}

case $1 in gcloud) shift; gcloud_login "$@" ;; *) "$@" ;; esac
echo .
