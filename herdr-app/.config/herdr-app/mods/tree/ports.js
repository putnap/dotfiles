// The ports each checkout's servers listen on: TCP listeners whose process works inside it, which
// is where a dev server started in a worktree runs. Apps outside any checkout (at /) never match,
// and agents are left out: every Claude listens on a localhost port of its own for its IDE bridge.
// Another machine's are read too when it is reached over ssh, which is what carries a port here.
// A server started in a Herdr terminal is that terminal's chat's alone (chatPortsKey), not every
// chat's in its checkout.
import { exec, agents, panes, terminals } from "herdr";
import { remoteMachines } from "./atuin-sync.js";

const AGENTS = new Set(["claude", "codex"]);

// { [portsKey]: [{ port, command, ssh }, ...] } for the checkouts ({ machine, top }) that have any,
// by port. `ssh` is the destination that carries the port to this Mac; null on this Mac.
export async function askPorts(checkouts) {
  const remote = (await remoteMachines().catch(() => [])).filter((m) => m.ssh);
  const places = [{ name: null, ssh: null }, ...remote];
  const found = await Promise.all(places.map((place) => portsOn(place, topsOn(place.name, checkouts))));
  return Object.assign({}, ...found);
}

export function portsKey(machine, top) {
  return `${machine ?? ""}:${top}`;
}

export function chatPortsKey(address) {
  return `chat:${address}`;
}

function topsOn(machine, checkouts) {
  return checkouts.filter((c) => (c.machine ?? null) === machine).map((c) => c.top);
}

// A machine out of reach has no ports this minute.
async function portsOn(place, tops) {
  if (tops.length === 0) return {};
  const servers = await askServers(place.name).catch(() => []);
  const found = {};
  for (const server of servers) {
    const chat = server.terminal ? chatOfTerminal(place.name ? `${place.name}/${server.terminal}` : server.terminal) : null;
    const top = checkoutOf(server.folder, tops);
    if (!chat && !top) continue;
    const key = chat ? chatPortsKey(chat) : portsKey(place.name, top);
    const ports = server.ports.map((port) => ({ port, command: server.command, ssh: place.ssh }));
    found[key] = uniqueByPort([...(found[key] ?? []), ...ports]);
  }
  return found;
}

// The chat a terminal belongs to: a chat's own, a pane in a chat's tab, or one a chat started (hc run).
function chatOfTerminal(address) {
  const isChat = (terminal) => agents().some((agent) => agent.address === terminal) || terminals().some((t) => t.address === terminal && t.status);
  if (isChat(address)) return address;
  const pane = panes().find((p) => p.terminal === address);
  const tabChat = pane && agents().find((agent) => panes().find((p) => p.pane === agent.pane)?.tab === pane.tab);
  if (tabChat) return tabChat.address;
  const parent = terminals().find((t) => t.address === address)?.parent;
  return parent && isChat(parent) ? parent : null;
}

// [{ command, folder, terminal, ports }]: the machine's listening processes, the folder each works
// in and the Herdr terminal it runs in, if any.
async function askServers(machine) {
  const listening = await exec("lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"], { on: machine });
  const servers = processes(listening.stdout).filter((p) => !AGENTS.has(p.command) && p.names.length > 0);
  if (servers.length === 0) return [];
  const pids = servers.map((p) => p.pid);
  const folders = await exec("lsof", ["-a", "-d", "cwd", "-p", pids.join(","), "-Fpn"], { on: machine });
  const folderOf = Object.fromEntries(processes(folders.stdout).map((p) => [p.pid, p.names[0]]));
  const terminalOf = await askTerminals(machine, pids);
  return servers.map((p) => ({ command: p.command, folder: folderOf[p.pid], terminal: terminalOf[p.pid] ?? null, ports: p.names.map(portOf).filter(Boolean) }));
}

// Herdr gives every process in its terminals HC_TERMINAL_ID: read from /proc on Linux, from ps -E on a Mac.
const TERMINAL_IDS = `
for pid in "$@"; do
  id=$({ tr '\\0' '\\n' < "/proc/$pid/environ" || ps -Eww -o command= -p "$pid" | tr ' ' '\\n'; } 2>/dev/null | sed -n 's/^HC_TERMINAL_ID=//p' | head -n 1)
  echo "$pid $id"
done`;

async function askTerminals(machine, pids) {
  const read = await exec("sh", ["-c", TERMINAL_IDS, "sh", ...pids], { on: machine }).catch(() => ({ stdout: "" }));
  return Object.fromEntries(read.stdout.split("\n").map((line) => line.trim().split(" ")).filter((words) => words.length === 2 && words[1]));
}

// lsof -F prints "p<pid>", then "c<command>" and "n<name>" lines for that process.
function processes(text) {
  const list = [];
  for (const line of text.split("\n")) {
    if (line.startsWith("p")) list.push({ pid: line.slice(1), command: "", names: [] });
    else if (line.startsWith("c") && list.length) list.at(-1).command = line.slice(1);
    else if (line.startsWith("n") && list.length) list.at(-1).names.push(line.slice(1));
  }
  return list;
}

// "*:5173", "127.0.0.1:3000", "[::1]:8080" -> 5173, 3000, 8080
function portOf(name) {
  return Number(name.match(/:(\d+)$/)?.[1]) || null;
}

// A server listening on both IPv4 and IPv6 reports its port twice.
function uniqueByPort(ports) {
  const byPort = new Map(ports.map((p) => [p.port, p]));
  return [...byPort.values()].sort((a, b) => a.port - b.port);
}

// The deepest checkout holding the folder, so a worktree nested in its repo wins over the repo.
function checkoutOf(folder, tops) {
  if (!folder) return null;
  const holding = tops.filter((top) => folder === top || folder.startsWith(top + "/"));
  return holding.sort((a, b) => b.length - a.length)[0] ?? null;
}
