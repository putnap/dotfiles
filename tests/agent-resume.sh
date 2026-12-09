#!/usr/bin/env bash
# Claude's resume hook (agents/.config/agent-setup/resume-hook.sh): each session event tells the
# terminal, in a signed OSC 7577 report, the command that brings the session back. A session
# mid-turn comes back with a prompt, one the person quit is forgotten, and one killed is kept.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
hook=$dotfiles/agents/.config/agent-setup/resume-hook.sh
scratch=$(cd "$(mktemp -d /tmp/agent-resume.XXXXXX)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
token=test-token-not-a-real-one

# The hook finds Claude among its ancestors and writes to Claude's terminal, so each event runs
# under a process named claude that owns a terminal; what reaches that terminal is the result.
cat > "$scratch/in-terminal.py" <<'EOF'
import os, pty, sys
seen = open(sys.argv[1], "wb")
def read(fd):
    data = os.read(fd, 4096)
    seen.write(data)
    return b""
pty.spawn(["bash", "-c", 'exec -a claude bash -c "bash \\"$HOOK\\" < \\"$EVENT\\""'], read)
EOF
said() {
  printf '%s' "$1" > "$scratch/event"
  HOOK=$hook EVENT=$scratch/event python3 -I "$scratch/in-terminal.py" "$scratch/seen" < /dev/null
  cat "$scratch/seen"
}
body() { sed -E $'s/^\033\\]7577;(.*):mac=[0-9a-f]{64}\033\\\\$/\\1/' <<< "$1"; }
words() { body "$1" | sed -E 's/.*:argv=//' | tr ',' '\n' | while read -r word; do printf '%s' "$word" | base64 -d; echo; done | paste -sd' ' -; }
sha256() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi; }

printf '%s\n' '{"type":"assistant","message":{"model":"claude-opus-5-5"}}' > "$scratch/transcript"
event() { jq -cn --arg name "$1" --arg transcript "$scratch/transcript" "{hook_event_name:\$name,session_id:\"abc-123\",transcript_path:\$transcript} + $2"; }

export OSC7577_TOKEN=$token
started=$(said "$(event SessionStart '{model:"claude-fable-5-2"}')")
[[ $(words "$started") == "claude --resume abc-123 --model claude-fable-5-2" ]] || fail "a started session reported: $(words "$started")"
[[ $started == *":mac=$(printf '%s:%s' "$(body "$started")" "$token" | sha256 | cut -c1-64)"* ]] || fail "the report is not signed with the terminal's token"
[[ $started != *"$token"* ]] || fail "the report gives the token away"

working=$(said "$(event UserPromptSubmit '{permission_mode:"auto"}')")
[[ $(words "$working") == "claude --resume abc-123 --model claude-opus-5-5 --permission-mode auto Resume working." ]] || fail "a session mid-turn reported: $(words "$working")"

idle=$(said "$(event Stop '{permission_mode:"auto"}')")
[[ $(words "$idle") == "claude --resume abc-123 --model claude-opus-5-5 --permission-mode auto" ]] || fail "a finished turn reported: $(words "$idle")"

quit=$(said "$(event SessionEnd '{reason:"prompt_input_exit"}')")
[[ $(body "$quit") =~ ^pid=[0-9]+:time=[0-9]+:clear=1$ ]] || fail "a session the person quit reported: $(body "$quit")"

killed=$(said "$(event SessionEnd '{reason:"other"}')")
[[ -z $killed ]] || fail "a killed session changed its record: $killed"

unset OSC7577_TOKEN
plain=$(said "$(event SessionStart '{}')")
[[ -z $plain ]] || fail "a terminal with no token got a report: $plain"
echo "ok agent resume"
