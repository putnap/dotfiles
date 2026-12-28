// What each chat last said, for the project panel: the question it waits on (AskUserQuestion), else
// the text of Claude's last reply, read off the end of its transcript.
import { exec } from "herdr";
import { askProcess } from "./prompts.js";

const LONGEST = 280;

// { address: words } for the running Claudes given, read once per machine.
export async function askLastSaid(addresses) {
  const processes = (await Promise.all(addresses.map((address) => askProcess({ address })))).filter((process) => process.pid);
  const machines = [...new Set(processes.map((process) => process.machine))];
  const found = await Promise.all(machines.map((machine) => saidOn(machine, processes.filter((process) => process.machine === machine))));
  return Object.assign({}, ...found);
}

// As prompts.js finds a process's transcript; only its end is read, as one runs to tens of megabytes.
const LAST_REPLIES = `
dir="\${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
for pid in "$@"; do
  session=$(sed -n 's/.*"sessionId":"\\([^"]*\\)".*/\\1/p' "$dir/sessions/$pid.json" 2>/dev/null)
  [ -n "$session" ] || continue
  echo "$pid $(tail -c 1000000 "$dir"/projects/*/"$session".jsonl 2>/dev/null | grep '"type":"assistant"' | grep -E '"type":"text"|"name":"AskUserQuestion"' | tail -n 1)"
done`;

// A machine out of reach says nothing this minute.
async function saidOn(machine, processes) {
  const read = await exec("sh", ["-c", LAST_REPLIES, "sh", ...processes.map((process) => String(process.pid))], { on: machine }).catch(() => ({ stdout: "" }));
  const saidOfPid = Object.fromEntries(read.stdout.split("\n").map(saidLine).filter(([, said]) => said));
  return Object.fromEntries(processes.filter((process) => saidOfPid[process.pid]).map((process) => [process.address, saidOfPid[process.pid]]));
}

// "<pid> <the transcript's line>" -> [pid, what it said].
function saidLine(line) {
  const at = line.indexOf(" ");
  return [line.slice(0, at), wordsOf(parsedEntry(line.slice(at + 1)))];
}

function wordsOf(entry) {
  const content = entry?.message?.content ?? [];
  const question = content.find((part) => part.type === "tool_use" && part.name === "AskUserQuestion")?.input?.questions?.[0]?.question;
  const text = content.filter((part) => part.type === "text").map((part) => part.text).join("\n");
  return shortened(question ?? text);
}

// The read starts mid-file, so its first line can be cut short.
function parsedEntry(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

// One plain line: markdown's marks and line breaks go, and a long reply is cut.
function shortened(text) {
  const plain = text.replace(/[*`#>]/g, "").replace(/^\s*[-•]\s+/gm, "").replace(/\s+/g, " ").trim();
  return plain.length > LONGEST ? `${plain.slice(0, LONGEST - 1).trimEnd()}…` : plain;
}
