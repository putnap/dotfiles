# What the transcripts of Claude sessions on this machine tell, a line each: the session, what it was first asked, what it
# last said (its transcript's own lines), the folders it last worked in, the pull requests it made, its permission mode; the
# session alone when it has no transcript; a last line of "." says that all were read. said.lua runs it: sh -c SCRIPT sh SESSION...
# Project folders begin with "-", so paths start with ./ for the programs not to read them as options.
cd "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" 2>/dev/null || { echo .; exit; }

# Only the end is read, as a transcript runs to tens of megabytes.
END=1000000

first_asked() { cat ./*/"$1".jsonl | grep -m1 '"lastPrompt":"'; }

# A question it waits on counts too.
last_said() { tail -c $END ./*/"$1".jsonl | grep '"type":"assistant"' | grep -E '"type":"text"|"name":"AskUserQuestion"' | tail -n 1; }

# The last six folders it, or a subagent of it, went to with "cd", the newest first.
worked_in() {
  ls -tr ./*/"$1".jsonl ./*/"$1"/subagents/*.jsonl | while read -r transcript; do tail -c $END "$transcript"; done |
    grep -o '"command":"cd /[^ "&;|]*' | sed 's/.*"cd //' |
    awk '{ seen[NR] = $0 } END { for (i = NR; i > 0 && n < 6; i--) if (!shown[seen[i]]++) { printf "%s ", seen[i]; n++ } }'
}

# Those Claude Code linked to the session, a subagent created, or a stacking tool says it created.
pull_requests_made() {
  {
    cat ./*/"$1".jsonl | grep '"type":"pr-link"' | grep -oE '"prUrl":"[^"]+"'
    cat ./*/"$1".jsonl ./*/"$1"/subagents/*.jsonl |
      grep -oE '"gitOperation":\{"pr":\{"number":[0-9]+,"url":"[^"]*","action":"created"|Created PR #[0-9]+ \(https://github\.com/[^)]+\)'
  } | grep -oE 'https://github\.com/[^/"]+/[^/"]+/pull/[0-9]+' | awk '!seen[$0]++ { printf "%s ", $0 }'
}

permission_mode() { cat ./*/"$1".jsonl | grep -o '"permissionMode":"[A-Za-z]*"' | tail -n 1 | cut -d '"' -f 4; }

for session; do
  if [ -z "$(ls ./*/"$session".jsonl)" ]; then echo "$session"; continue; fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$session" "$(first_asked "$session")" "$(last_said "$session")" "$(worked_in "$session")" "$(pull_requests_made "$session")" "$(permission_mode "$session")"
done 2>/dev/null
echo .
