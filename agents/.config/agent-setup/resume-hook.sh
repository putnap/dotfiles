#!/usr/bin/env bash
# Claude's session hook: tells the terminal how to bring this session back (the Program Resume
# Protocol, OSC 7577), so a terminal lost to a reboot returns as this session, not a bare shell.
set -euo pipefail

main() {
  [[ -n ${OSC7577_TOKEN:-} ]] || exit 0
  local input claude terminal body
  input=$(cat)
  claude=$(claude_pid) || exit 0
  terminal=$(terminal_of "$claude") || exit 0
  body=$(report "$claude" "$input")
  [[ -n $body ]] || exit 0
  printf '\033]7577;%s:mac=%s\033\\' "$body" "$(mac "$body")" > "$terminal"
}

# What the terminal should remember after this event; empty leaves its record as it is.
# A session cut off mid-turn comes back with a prompt, so it carries on by itself.
report() {
  local claude=$1 input=$2 event reason
  event=$(jq -r '.hook_event_name' <<< "$input")
  reason=$(jq -r '.reason // empty' <<< "$input")
  case "$event:$reason" in
    SessionStart:*|Stop:*) remember "$claude" "$input";;
    UserPromptSubmit:*) remember "$claude" "$input" 'Resume working.';;
    SessionEnd:prompt_input_exit|SessionEnd:logout) forget "$claude";;
  esac
}

remember() {
  local claude=$1 input=$2 model mode words=()
  words=(claude --resume "$(jq -r '.session_id' <<< "$input")")
  model=$(model "$input")
  mode=$(jq -r '.permission_mode // empty' <<< "$input")
  if [[ -n $model ]]; then words+=(--model "$model"); fi
  if [[ -n $mode ]]; then words+=(--permission-mode "$mode"); fi
  words+=("${@:3}")
  printf 'pid=%s:time=%s:argv=%s' "$claude" "$(date +%s)" "$(encoded "${words[@]}")"
}

forget() {
  printf 'pid=%s:time=%s:clear=1' "$1" "$(date +%s)"
}

# Only SessionStart names the model; later events read it from the session's last answer.
model() {
  local input=$1 named transcript
  named=$(jq -r '.model // empty' <<< "$input")
  transcript=$(jq -r '.transcript_path // empty' <<< "$input")
  if [[ -z $named && -f $transcript ]]; then
    named=$(tail -n 200 "$transcript" | jq -r 'select(.type == "assistant") | .message.model | select(. != "<synthetic>")' | tail -n 1)
  fi
  printf '%s\n' "$named"
}

encoded() {
  local word joined=
  for word in "$@"; do joined+=${joined:+,}$(printf '%s' "$word" | base64 | tr -d '\n'); done
  printf '%s' "$joined"
}

# printf is a builtin, so the token never shows in the process list.
mac() {
  printf '%s:%s' "$1" "$OSC7577_TOKEN" | sha256 | cut -c1-64
}

# Linux has sha256sum, a Mac has shasum.
sha256() {
  if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi
}

# The hook runs under a shell Claude started, so Claude is the nearest ancestor of that name.
claude_pid() {
  local pid=$PPID
  while [[ $pid -gt 1 ]]; do
    if [[ $(basename -- "$(ps -o args= -p "$pid" | awk '{print $1}')") == claude ]]; then
      printf '%s\n' "$pid"
      return
    fi
    pid=$(ps -o ppid= -p "$pid" | tr -d ' ')
  done
  return 1
}

# A hook has no terminal of its own; Claude's is where the report goes. A headless Claude has none.
terminal_of() {
  local name
  name=$(ps -o tty= -p "$1" | tr -d ' ')
  [[ -c /dev/$name ]] && printf '/dev/%s\n' "$name"
}

main
