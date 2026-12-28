// Where each chat works: a Claude started in one checkout often works in a worktree it made,
// reaching it with `cd <path> && …` in its commands, or hands the work to subagents that do, so the
// folders last cd'd into are read off the end of its transcript and its subagents', for the project
// panel to show their pull requests and changes. A chat that moves on to another branch leaves its
// pull request behind, so the pull requests each session made are read off its transcripts too.
import { exec } from "herdr";
import { askProcess } from "./prompts.js";

// { address: [folder, …] } for the running Claudes given, newest first, read once per machine.
export async function askWorkedIn(addresses) {
  const processes = (await Promise.all(addresses.map((address) => askProcess({ address })))).filter((process) => process.pid);
  const machines = [...new Set(processes.map((process) => process.machine))];
  const found = await Promise.all(machines.map((machine) => workedOn(machine, processes.filter((process) => process.machine === machine))));
  return Object.assign({}, ...found);
}

// { session: [pull request url, …] } of the chats given ({ machine, session }, running or ended),
// read once per machine.
export async function askPullRequestsMade(chats) {
  const machines = [...new Set(chats.map((chat) => chat.machine))];
  const found = await Promise.all(machines.map((machine) => pullRequestsMadeOn(machine, chats.filter((chat) => chat.machine === machine).map((chat) => chat.session))));
  return Object.assign({}, ...found);
}


// As said.js reads a transcript's end; the last six distinct absolute folders cd'd into, as a chat's
// subagents may each work in a worktree. Its transcripts are read oldest first, so the newest cd is last.
const LAST_FOLDERS = `
dir="\${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
for pid in "$@"; do
  session=$(sed -n 's/.*"sessionId":"\\([^"]*\\)".*/\\1/p' "$dir/sessions/$pid.json" 2>/dev/null)
  [ -n "$session" ] || continue
  echo "$pid $(ls -tr "$dir"/projects/*/"$session".jsonl "$dir"/projects/*/"$session"/subagents/*.jsonl 2>/dev/null |
    while read -r transcript; do tail -c 1000000 "$transcript"; done | grep -o '"command":"cd /[^ "&;|]*' | sed 's/.*"cd //' |
    awk '{ seen[NR] = $0 } END { for (i = NR; i > 0 && n < 6; i--) if (!shown[seen[i]]++) { printf "%s ", seen[i]; n++ } }')"
done`;

// A session's pull requests, as Claude Code links them to it (pr-link: those it opened, pushed to
// or edited). A subagent's aren't linked to its parent, so its gitOperation "created" counts, and so
// does a stacking tool's "Created PR #N (url)", which Claude Code doesn't recognise.
const PULL_REQUESTS_MADE = `
# Project folders begin with "-", so paths start with ./ for cat not to read them as options.
cd "\${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" 2>/dev/null || exit 0
for session in "$@"; do
  echo "$session $( { cat ./*/"$session".jsonl 2>/dev/null | grep '"type":"pr-link"' | grep -oE '"prUrl":"[^"]+"'
    cat ./*/"$session".jsonl ./*/"$session"/subagents/*.jsonl 2>/dev/null |
      grep -oE '"gitOperation":\\{"pr":\\{"number":[0-9]+,"url":"[^"]*","action":"created"|Created PR #[0-9]+ \\(https://github\\.com/[^)]+\\)'
  } | grep -oE 'https://github\\.com/[^/"]+/[^/"]+/pull/[0-9]+' | awk '!seen[$0]++ { printf "%s ", $0 }')"
done`;

// A machine out of reach names nothing this minute.
async function pullRequestsMadeOn(machine, sessions) {
  const read = await exec("sh", ["-c", PULL_REQUESTS_MADE, "sh", ...sessions], { on: machine }).catch(() => ({ stdout: "" }));
  return wordsByFirst(read.stdout);
}

// A machine out of reach names nothing this minute.
async function workedOn(machine, processes) {
  const read = await exec("sh", ["-c", LAST_FOLDERS, "sh", ...processes.map((process) => String(process.pid))], { on: machine }).catch(() => ({ stdout: "" }));
  const wordsOfPid = wordsByFirst(read.stdout);
  return Object.fromEntries(processes.filter((process) => wordsOfPid[process.pid]).map((process) => [process.address, wordsOfPid[process.pid]]));
}

// "key word word…" lines as { key: [word, …] }; a line with no words after its key is left out.
function wordsByFirst(stdout) {
  return Object.fromEntries(stdout.split("\n").map((line) => line.trim().split(" ")).filter((words) => words.length > 1).map(([key, ...words]) => [key, words]));
}
