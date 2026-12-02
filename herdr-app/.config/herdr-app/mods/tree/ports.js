// The ports each checkout's servers listen on: TCP listeners whose process works inside it, which
// is where a dev server started in a worktree runs. Apps outside any checkout (at /) never match,
// and agents are left out: every Claude listens on a localhost port of its own for its IDE bridge.
// Another machine's are read too when it is reached over ssh, which is what carries a port here.
import { exec } from "herdr";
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

function topsOn(machine, checkouts) {
  return checkouts.filter((c) => (c.machine ?? null) === machine).map((c) => c.top);
}

// A machine out of reach has no ports this minute.
async function portsOn(place, tops) {
  if (tops.length === 0) return {};
  const servers = await askServers(place.name).catch(() => []);
  const found = {};
  for (const server of servers) {
    const top = checkoutOf(server.folder, tops);
    if (!top) continue;
    const key = portsKey(place.name, top);
    const ports = server.ports.map((port) => ({ port, command: server.command, ssh: place.ssh }));
    found[key] = uniqueByPort([...(found[key] ?? []), ...ports]);
  }
  return found;
}

// [{ command, folder, ports }]: the machine's listening processes and the folder each works in.
async function askServers(machine) {
  const listening = await exec("lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"], { on: machine });
  const servers = processes(listening.stdout).filter((p) => !AGENTS.has(p.command) && p.names.length > 0);
  if (servers.length === 0) return [];
  const folders = await exec("lsof", ["-a", "-d", "cwd", "-p", servers.map((p) => p.pid).join(","), "-Fpn"], { on: machine });
  const folderOf = Object.fromEntries(processes(folders.stdout).map((p) => [p.pid, p.names[0]]));
  return servers.map((p) => ({ command: p.command, folder: folderOf[p.pid], ports: p.names.map(portOf).filter(Boolean) }));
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
