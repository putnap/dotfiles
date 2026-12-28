// What each Claude agent was first asked, to name the ones that set no title of their own: the
// devbox blocks the request Claude titles its sessions with, so its terminals stay "Claude Code".
import { exec, hc } from "herdr";

const UNTITLED = "Claude Code";
const LONGEST = 80;

// { address: prompt } for every untitled Claude agent, read once per machine.
export async function askFirstPrompts(agents) {
  const untitled = agents.filter((agent) => agent.app === "claude-code" && agent.title === UNTITLED);
  const processes = (await Promise.all(untitled.map(askProcess))).filter((process) => process.pid);
  const machines = [...new Set(processes.map((process) => process.machine))];
  const found = await Promise.all(machines.map((machine) => promptsOn(machine, processes.filter((process) => process.machine === machine))));
  return Object.assign({}, ...found);
}

// An agent's address says its machine ("devbox/t3p"); none is this computer.
export async function askProcess(agent) {
  const [, machine = null] = agent.address.split("/").reverse();
  const shown = await hc(["get", agent.address, "--json"]);
  const pid = shown.code === 0 ? JSON.parse(shown.stdout).foreground?.pid : null;
  return { address: agent.address, machine, pid };
}

// Claude keeps each process's session id in sessions/<pid>.json and writes the prompt it is on
// into the session's transcript as a "lastPrompt", so the first one is the first prompt. An agent
// started with its prompt as an argument writes one line without it first.
const FIRST_PROMPTS = `
dir="\${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
for pid in "$@"; do
  session=$(sed -n 's/.*"sessionId":"\\([^"]*\\)".*/\\1/p' "$dir/sessions/$pid.json" 2>/dev/null)
  echo "$pid $(grep -m1 '"lastPrompt":"' "$dir"/projects/*/"$session".jsonl 2>/dev/null)"
done`;

// A machine out of reach names nothing this minute.
async function promptsOn(machine, processes) {
  const pids = processes.map((process) => String(process.pid));
  const read = await exec("sh", ["-c", FIRST_PROMPTS, "sh", ...pids], { on: machine }).catch(() => ({ stdout: "" }));
  const promptOfPid = Object.fromEntries(read.stdout.split("\n").map(promptLine).filter(([, prompt]) => prompt));
  return Object.fromEntries(processes.filter((process) => promptOfPid[process.pid]).map((process) => [process.address, promptOfPid[process.pid]]));
}

// "<pid> <the transcript's line>" -> [pid, the prompt's first line]; no prompt when it has none yet.
function promptLine(line) {
  const [pid, entry] = [line.slice(0, line.indexOf(" ")), line.slice(line.indexOf(" ") + 1)];
  return [pid, entry.startsWith("{") ? firstLine(JSON.parse(entry).lastPrompt ?? "") : ""];
}

function firstLine(prompt) {
  return prompt.trim().split("\n")[0].slice(0, LONGEST);
}
