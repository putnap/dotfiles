// Rex as herdr-app's `herdr` module, for the hub's files. What Rex has open comes from a file the tree keeps current
// (tree/linear.lua). What the hub asks Rex to do is written down as its answer, which the tree takes once the hub closed.
import { execFile } from "node:child_process";
import { mkdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { MODS } from "./modules.js";

const STATE = `${process.env.XDG_STATE_HOME || `${homedir()}/.local/state`}/rex-tree`;
const LARGEST_OUTPUT = 64 * 1024 * 1024;
const THIS_COMPUTER = "local";
const OWN_BLOCK = process.env.REX_BLOCK;

// kind: "hub" or "context". worldFile: the tree's. here: the block of the terminal this was opened over or beside. answerFile: the hub's.
const opened = { kind: null, worldFile: null, here: null, answerFile: null };
// { machines: [{ label, ssh }], terminals: [{ block, window, session, project, machine, folder, main, branch, status }] },
// main being the main checkout, and status an agent's.
let known = { at: 0, machines: [], terminals: [] };
const asked = [];
const underway = new Set();
let closing = false;

export function open(kind, worldFile, here, answerFile) {
  Object.assign(opened, { kind, worldFile, here, answerFile });
  mkdirSync(STATE, { recursive: true });
  readWorld();
}

// Reads it again when the tree wrote it anew; answers whether it did.
export function readWorld() {
  const at = statSync(opened.worldFile).mtimeMs;
  if (at === known.at) return false;
  const { machines, terminals } = JSON.parse(readFileSync(opened.worldFile, "utf8"));
  known = { at, machines: Object.values(machines), terminals: chatsFirst(Object.values(terminals).filter((terminal) => terminal.block !== OWN_BLOCK)) };
  return true;
}

// The hub takes a space's first terminal for where the space is, and a shell beside a chat may be anywhere.
function chatsFirst(terminals) {
  return terminals.toSorted((a, b) => Boolean(b.status) - Boolean(a.status));
}

// ── what the hub reads ───────────────────────────────────────────────────────

const { colors, ansi, foreground, background } = JSON.parse(readFileSync(`${MODS}/../themes/catppuccin-mocha.json`, "utf8"));
const THEME = { ...colors, foreground, background, ...Object.fromEntries(ansi.map((color, i) => [`ansi${i}`, color])) };

export const theme = () => THEME;
export const props = () => ({ overlay: "hub", context: opened.kind === "context" });
export const checking = () => false;
export const window = () => null;
// The hub keeps its files in linear-hub under it.
export const appHome = () => STATE;
// herdr-app's way to send a mod a command; here the keys come straight from the terminal.
export const nextCommand = () => new Promise(() => {});

// A chat of Rex is a session of its own: what herdr calls a space.
export function spaces() {
  const sessions = Map.groupBy(known.terminals, (terminal) => terminal.session);
  return [...sessions].map(([id, terminals]) => ({
    id, machine: machineOf(terminals[0]), folder: terminals[0].folder, branch: terminals[0].branch,
    tabs: [...new Set(terminals.map((terminal) => terminal.window))].map((window) => ({ id: window })),
    active: terminals.some((terminal) => terminal.block === opened.here),
  }));
}

export function panes() {
  const terminals = known.terminals.map((terminal) => ({ pane: terminal.block, tab: terminal.window, branch: terminal.branch, cwd: terminal.folder }));
  return opened.kind === "context" ? [...terminals, { pane: OWN_BLOCK, tab: here()?.window, mod: "linear-hub" }] : terminals;
}

export function agents() {
  return known.terminals.filter((terminal) => terminal.status).map((terminal) => ({ pane: terminal.block, address: addressOf(terminal), status: terminal.status }));
}

export function focused() {
  const terminal = here();
  if (!terminal) return null;
  return { space: terminal.session, tab: terminal.window, pane: terminal.block, terminal: terminal.block, agent: terminal.status ? addressOf(terminal) : null, cwd: terminal.folder };
}

function here() {
  return known.terminals.find((terminal) => terminal.block === opened.here);
}

// herdr names no machine for this computer.
function machineOf(terminal) {
  return terminal.machine === THIS_COMPUTER ? null : terminal.machine;
}

// As herdr names another machine's: that is how the hub knows an agent can't read this computer's files.
function addressOf(terminal) {
  return terminal.machine === THIS_COMPUTER ? terminal.block : `${terminal.machine}/${terminal.block}`;
}

const blockAt = (address) => address.split("/").at(-1);

// ── what the hub does ────────────────────────────────────────────────────────

const DOES = {
  "agent.focus": ({ terminal }) => asked.push({ does: "go_to", block: blockAt(terminal) }),
  "space.select": ({ id }) => asked.push({ does: "go_to", block: firstIn(id) }),
  "space.new": ({ folder, machine, argv }) => asked.push({ does: "start", machine: machine || THIS_COMPUTER, folder, command: argv }),
  "pane.close": () => closeOverlay(),
};

export function run(name, args) {
  DOES[name](args);
}

// The only one the hub opens: removing the worktree of a space.
export function openOverlay({ props: { space } }) {
  asked.push({ does: "remove_worktree", block: firstIn(space) });
}

function firstIn(session) {
  return known.terminals.find((terminal) => terminal.session === session).block;
}

// The hub may still ask for something in the same breath.
export function closeOverlay() {
  if (closing) return;
  closing = true;
  setTimeout(finish, 0);
}

async function finish() {
  for (const one of asked) if (one.does === "start") one.project = await projectOf(one);
  if (asked.length) writeFileSync(opened.answerFile, JSON.stringify(asked));
  await Promise.allSettled(underway);
  process.exit(0);
}

// The project whose chats work in that repository: the one you are in, when it does.
async function projectOf({ machine, folder }) {
  const common = await exec("git", ["rev-parse", "--path-format=absolute", "--git-common-dir"], { cwd: folder, on: machine });
  const main = common.stdout.trim().replace(/\/\.git$/, "");
  const there = known.terminals.filter((terminal) => terminal.machine === machine && terminal.main === main);
  return (there.find((terminal) => terminal.project === here()?.project) ?? there[0] ?? here()).project;
}

export function notify({ title, body }) {
  const script = ["-e", "on run {theTitle, theText}", "-e", "display notification theText with title theTitle", "-e", "end run"];
  const shown = exec("osascript", [...script, title, body]);
  underway.add(shown);
}

export function copy(text) {
  const child = execFile("pbcopy");
  child.stdin.end(text);
}

// ── programs ─────────────────────────────────────────────────────────────────

// Resolves with { code, stdout, stderr }, whatever becomes of it. on: the machine, none for this computer.
export function exec(command, args = [], { cwd, on, timeout } = {}) {
  if (command === "hc") return sendToTerminal(args);
  const ssh = known.machines.find((machine) => machine.label === on)?.ssh;
  if (!ssh) return start(command, args, { cwd, timeout });
  const there = [command, ...args].map(quoted).join(" ");
  return start("ssh", ["-o", "BatchMode=yes", "-o", "ConnectTimeout=5", ssh, cwd ? `cd ${quoted(cwd)} && ${there}` : there], { timeout });
}

function start(command, args, options) {
  return new Promise((resolve) => {
    const child = execFile(command, args, { ...options, maxBuffer: LARGEST_OUTPUT }, (problem, stdout, stderr) => {
      resolve({ code: problem ? (Number.isInteger(problem.code) ? problem.code : 1) : 0, stdout, stderr: stderr || (problem ? problem.message : "") });
    });
    child.stdin?.end();
  });
}

// `hc send TERMINAL TEXT`, as Rex does it. It looks for a block in its own session unless told another.
function sendToTerminal([, address, text]) {
  const { session, block } = known.terminals.find((terminal) => terminal.block === blockAt(address));
  return start(`${process.env.REX_BIN_DIR}/rex`, ["send", "--submit", "-s", session, "-b", block, "--", text], {});
}

function quoted(word) {
  return `'${word.replaceAll("'", "'\\''")}'`;
}

// ── what the hub keeps ───────────────────────────────────────────────────────

const KEPT_IN = `${STATE}/linear-hub.json`;

function kept() {
  try {
    return JSON.parse(readFileSync(KEPT_IN, "utf8"));
  } catch {
    return {};
  }
}

// The browser's, which Bun lacks. Read each time, as another window's hub may have written it.
globalThis.localStorage = {
  getItem: (name) => kept()[name] ?? null,
  setItem: (name, value) => writeFileSync(KEPT_IN, JSON.stringify({ ...kept(), [name]: String(value) }), { mode: 0o600 }),
};
