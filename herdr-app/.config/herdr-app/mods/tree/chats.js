// What the projects' menus, dialogs and drags do: start a chat (Claude in a tab of its own, with a
// session id chosen here), bring an ended one back, and move chats between projects. Each reads
// the saved projects just before it saves, so a chat starting meanwhile isn't lost.
import { hc, exec, run, spaces, panes, focused, terminals, notify, shared, setShared, openOverlay, readTextFile, appHome } from "herdr";
import { savedProjects, saveProjects, newChat, addProject, moveChat, updateChat, findChat, rememberChats, PROJECT_LABEL, NO_PROJECT } from "./projects.js";
import { askProcess } from "./prompts.js";
import { savedPlaces, placeHolding } from "./places.js";

// Asks where a new chat starts, then starts it there. then: { start, title, ... } says what for
// (STARTS); near ({ machine, folder }), which machine and repository to offer first. The sidebar
// runs the picker (tree.pick-place): a menu or dialog asking it closes before the picker is done.
export function askPlace(then, near) {
  setShared(PLACE_REQUEST, { then, near: { machine: near.machine ?? null, folder: near.folder ?? "" } });
  run("tree.pick-place");
}

// The picker (new-chat.sh: fzf, machine then repository) in a popup over the window; once it exits,
// what it was asked for starts where it was picked. Esc picks nothing.
export async function pickPlace() {
  const { then, near } = shared(PLACE_REQUEST);
  const argv = ["bash", `${appHome()}/mods/tree/new-chat.sh`, PLACE_CHOICE, near.machine ?? "", then.title, usedRows(near)];
  const popup = await openPopup(argv);
  if (!popup) return;
  await waitForExit(popup);
  const picked = ((await readTextFile(PLACE_CHOICE).catch(() => null)) ?? "").trim();
  if (picked) await STARTS[then.start](then, pickedPlace(picked));
}

const PLACE_REQUEST = "tree.place-request";
const PLACE_CHOICE = "/tmp/herdr-app-tree-new-chat.choice";

// What a picked place starts.
const STARTS = {
  "project-chat": (then, place) => startChatIn(then.projectId, place),
  "new-project": (then, place) => startProject(then.name, place),
  loose: (_then, place) => startLooseChat(place),
  shell: (_then, place) => startShell(place),
};

// The repositories the sidebar has used as "machine<TAB>folder" ("-" for this computer), the one
// near first.
function usedRows(near) {
  const places = savedPlaces();
  const at = placeHolding(places, near);
  const ordered = at === -1 ? places : [places[at], ...places.filter((_p, i) => i !== at)];
  return ordered.map((p) => `${p.machine ?? "-"}\t${p.folder}`).join("\n");
}

function pickedPlace(line) {
  const [machine, folder] = line.split("\t");
  return { machine: machine === "-" ? null : machine, folder };
}

// As the keys mod's: a terminal over the window that closes when its program exits. A dialog takes
// the keyboard itself; pane.focus can't reach a terminal in one ("no such pane").
async function openPopup(argv) {
  const started = await hc(["run", "--bg", "--json", "--no-parent", "--", ...argv]);
  if (started.code !== 0) return notify({ title: "The picker didn't start", body: started.stderr.trim(), level: "error" });
  const { address } = JSON.parse(started.stdout);
  openOverlay({ kind: "dialog", width: 0.6, height: 0.6, layout: popupLayout(address) });
  return address;
}

// The popup mod ends the terminal when the popup is dismissed, by a click beside it say.
function popupLayout(terminal) {
  return { type: "column", children: [
    { type: "block", size: { px: 0 }, content: { mod: "popup", props: { terminal } } },
    { type: "block", content: { terminal } },
  ] };
}

// hc wait checks in every few minutes while the terminal still runs.
async function waitForExit(terminal) {
  for (;;) {
    const waited = await hc(["wait", terminal, "--json"]);
    if (waited.code !== 0 || JSON.parse(waited.stdout).reason !== "timeout") return;
  }
}

// Where you are: the focused terminal's folder, on its machine, in its space; what the place
// picker offers first when nothing else says where.
export function focusedPlace() {
  const here = focused();
  const space = spaces().find((s) => s.id === here?.space);
  return { machine: space?.machine ?? null, folder: here?.cwd || space?.folder || "", space: space?.id ?? null };
}

// A project whose main chat is a new Claude session. place: { machine, folder }, as picked.
export async function startProject(name, place) {
  const chat = await startChat(inNewSpace(place));
  if (chat) saveProjects(addProject(savedProjects(), name, chat));
}

// A project whose main chat is one already running, taken from the tree or another project.
export function projectFromChat(name, chat) {
  saveProjects(addProject(moveChat(savedProjects(), chat, null), name, chat));
  if (!chat.session) rememberSession(chat);
}

export async function startChatIn(projectId, place) {
  const chat = await startChat(inNewSpace(place));
  if (chat) saveProjects(moveChat(savedProjects(), chat, projectId));
}

// A chat in no project: nothing keeps it once it ends, so Claude picks its own session id.
export async function startLooseChat(place) {
  await runClaude(inNewSpace(place), []);
}

// A login shell in a space of its own; the sidebar lists it under No project's Shells.
export async function startShell(place) {
  await runInNewTab(inNewSpace(place), ["zsh", "-l"], "The shell");
}

// Into a project, or with null out of every one: a running chat to "No project", labelled so
// whoever started it doesn't take it back, an ended one let go.
export function moveToProject(chat, projectId) {
  saveProjects(moveChat(savedProjects(), chat, projectId));
  if (projectId && !chat.session) rememberSession(chat);
  if (!projectId && chat.address) hc(["label", chat.address, `${PROJECT_LABEL}=none`]);
}

// Claudes that joined a project (by its label or their starter's) are kept as its chats, to come
// back to once they end. rows: the sidebar's (model.js).
export function keepJoinedChats(rows) {
  const joined = rows.filter((row) => row.joined);
  if (joined.length > 0) saveProjects(joined.reduce((projects, row) => moveChat(projects, row.chat, row.projectId), savedProjects()));
}

// Each running chat's terminal names its project (herdr.project), so the Claude in it can read
// which project it is in (the agents' rule "Projects in Herdr").
export function labelProjectChats() {
  const labelOf = Object.fromEntries(terminals().filter((t) => t.state === "live").map((t) => [t.address, t.labels?.[PROJECT_LABEL]]));
  for (const project of savedProjects()) {
    const unlabelled = project.chats.filter((chat) => chat.address in labelOf && labelOf[chat.address] !== project.name);
    for (const chat of unlabelled) hc(["label", chat.address, `${PROJECT_LABEL}=${project.name}`]);
  }
}

// A Claude a key opens (a new tab or split) has no starter hc knows: the pane focused just before
// its own is taken as one, so it opens in that terminal's project. trail: the panes focused
// lately, oldest first; rows: the sidebar's, which say each Claude's section (zone).
export function joinOpenersProject(fresh, trail, rows) {
  const zoneOf = Object.fromEntries(rows.filter((row) => row.agent).map((row) => [row.agent.address, row.zone]));
  const unstarted = new Set(terminals().filter((t) => !t.parent && !t.labels?.[PROJECT_LABEL]).map((t) => t.address));
  for (const agent of fresh.filter((a) => unstarted.has(a.address))) {
    const at = trail.lastIndexOf(agent.pane);
    const opener = at > 0 ? panes().find((p) => p.pane === trail[at - 1])?.terminal : null;
    const projectId = opener ? zoneOf[opener] : null;
    if (projectId && projectId !== NO_PROJECT) hc(["label", agent.address, `${PROJECT_LABEL}=${projectId}`]);
  }
}

// An ended chat's session again, in its folder and the space it last ran in, in the permission
// mode it last ran in. One that
// never got a message has nothing to resume (Claude writes no transcript), and one whose session
// was never read has none known: either starts afresh, so a project's main chat always comes back.
export async function resumeChat(chatId) {
  const { chat } = findChat(savedProjects(), chatId);
  const session = chat.session ?? uuid();
  const place = { machine: chat.machine, folder: chat.folder, space: ownSpace(chat) };
  const transcript = chat.session ? await askTranscript(chat) : { found: false };
  const args = transcript.found ? ["--resume", session, ...transcript.mode] : ["--session-id", session];
  const address = await runClaude(place, args);
  if (address) saveProjects(updateChat(savedProjects(), chatId, { address, session }));
}

// A chat that ended before its first message leaves nothing to come back to, so it leaves its
// project; the main chat stays, as the project's header. running: as rememberRunningChats'.
export async function forgetEmptyChats(running) {
  const live = new Set(terminals().filter((t) => t.state === "live").map((t) => t.address));
  const ended = savedProjects().flatMap((p) => p.chats.slice(1)).filter((chat) => chat.session && !(chat.address in running) && !live.has(chat.address));
  const found = await Promise.all(ended.map(askTranscript));
  const empty = ended.filter((_chat, i) => found[i].answered && !found[i].found);
  if (empty.length > 0) saveProjects(empty.reduce((projects, chat) => moveChat(projects, chat, null), savedProjects()));
}

// A running agent from the tree as a chat; its session is read once it's in a project.
export function chatOfAgent(agent) {
  const folder = panes().find((p) => p.pane === agent.pane)?.cwd ?? "";
  return newChat({ title: agent.title, machine: machineOf(agent.address), folder, address: agent.address, session: null });
}

// The running chats' sessions (/clear starts another), titles and spaces, saved when any changed.
// running: { address: { title, space } } for every running chat.
export async function rememberRunningChats(running) {
  const chats = savedProjects().flatMap((p) => p.chats).filter((chat) => chat.address in running);
  const sessions = await askSessions(chats.map((chat) => chat.address));
  const factsOf = Object.fromEntries(chats.map((chat) => [chat.address, { ...sessions[chat.address], ...running[chat.address] }]));
  const projects = savedProjects();
  const remembered = rememberChats(projects, factsOf);
  if (JSON.stringify(remembered) !== JSON.stringify(projects)) saveProjects(remembered);
}

async function rememberSession(chat) {
  const sessions = await askSessions([chat.address]);
  if (sessions[chat.address]) saveProjects(updateChat(savedProjects(), chat.id, sessions[chat.address]));
}

async function startChat(place) {
  const session = uuid();
  const address = await runClaude(place, ["--session-id", session]);
  return address ? newChat({ title: "New chat", machine: place.machine, folder: place.folder, address, session }) : null;
}

// A chat comes back in the space it last ran in, else in a new one of its own.
function ownSpace(chat) {
  return spaces().some((space) => space.id === chat.space) ? chat.space : null;
}

// Herdr makes a started terminal's pane a moment after hc run returns, and focusing it before
// fails; the sidebar, which renders as panes come, focuses it once there. Shared, as a menu starts some.
const STARTED_CHAT = "tree.started-chat";

export function focusStartedChat() {
  const address = shared(STARTED_CHAT);
  if (!address || !panes().some((p) => p.terminal === address)) return;
  setShared(STARTED_CHAT, null);
  run("pane.focus", { terminal: address });
}

// A session started without a tab (an agent's hc run --bg) gets one, and is focused once it shows.
// Herdr shows a terminal labelled with a space and a tab on its machine, and makes the ones it
// doesn't know: a new space in the session's folder. terminal.keep can't, from another machine's space.
export function giveSpace({ address }) {
  hc(["label", address, `herdr.space=sp${hexId(32)}`, `herdr.tab=tb${hexId(32)}`]);
  setShared(STARTED_CHAT, address);
}

// A new chat opens in a new space of its own, never as a tab beside another chat in that folder.
function inNewSpace({ machine, folder }) {
  return { machine, folder, space: null };
}

// Claude through the machine's login shell, as a person starts it. Herdr shows a terminal labelled
// with a space and a tab, making the tab, and the space when it doesn't know it.
async function runClaude(place, args) {
  return runInNewTab(place, ["zsh", "-lic", 'exec "$@"', "zsh", "claude", ...args], "Claude");
}

// argv in a new tab of the space (a new space without one), focused once Herdr shows it; what
// names it if it fails.
async function runInNewTab(place, argv, what) {
  const { address, error } = await startInNewTab(place, [], argv);
  if (error) {
    notify({ title: `${what} didn't start`, body: error, level: "error" });
    return null;
  }
  setShared(STARTED_CHAT, address);
  return address;
}

// { address } of what started, unfocused, or { error }. labels: hc run's --label arguments besides the tab's.
export async function startInNewTab({ machine, folder, space }, labels, argv) {
  const on = machine ? ["--on", machine] : [];
  const cwd = folder ? ["--cwd", folder] : [];
  const tab = ["--label", `herdr.space=${space ? localId(space) : `sp${hexId(32)}`}`, "--label", `herdr.tab=tb${hexId(32)}`];
  const started = await hc(["run", "--bg", "--json", "--keep", "--no-parent", ...on, ...cwd, ...tab, ...labels, "--", ...argv]);
  return started.code === 0 ? { address: JSON.parse(started.stdout).address } : { error: started.stderr.trim() };
}

// { address: { session, folder } } for each running Claude, read once per machine.
async function askSessions(addresses) {
  const processes = (await Promise.all(addresses.map((address) => askProcess({ address })))).filter((process) => process.pid);
  const machines = [...new Set(processes.map((process) => process.machine))];
  const found = await Promise.all(machines.map((machine) => sessionsOn(machine, processes.filter((process) => process.machine === machine))));
  return Object.assign({}, ...found);
}

// Claude keeps each process's session id and the folder it began in at sessions/<pid>.json.
const SESSION_FILES = `
dir="\${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
for pid in "$@"; do echo "$pid $(tr -d '\\n' < "$dir/sessions/$pid.json" 2>/dev/null)"; done`;

// A machine out of reach says nothing this time.
async function sessionsOn(machine, processes) {
  const read = await exec("sh", ["-c", SESSION_FILES, "sh", ...processes.map((process) => String(process.pid))], { on: machine }).catch(() => ({ stdout: "" }));
  const fileOf = Object.fromEntries(read.stdout.split("\n").map(sessionLine).filter(([, file]) => file));
  return Object.fromEntries(processes.filter((process) => fileOf[process.pid]).map((process) => [process.address, fileOf[process.pid]]));
}

// "<pid> <sessions/<pid>.json>" -> [pid, { session, folder }]; nothing for a pid without one.
function sessionLine(line) {
  const at = line.indexOf(" ");
  const text = line.slice(at + 1);
  if (!text.startsWith("{")) return [line.slice(0, at), null];
  const file = JSON.parse(text);
  return [line.slice(0, at), { session: file.sessionId, folder: file.cwd }];
}

// Whether Claude wrote the chat's transcript, and the permission mode it last ran in, read off it
// as the keys mod's fork does: it can be too long to read whole. A machine out of reach answers nothing.
const TRANSCRIPT = `
for file in "\${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$1".jsonl; do
  [ -f "$file" ] || continue
  echo transcript
  grep -o '"permissionMode":"[A-Za-z]*"' "$file" | tail -n 1
  exit 0
done`;

async function askTranscript(chat) {
  const read = await exec("sh", ["-c", TRANSCRIPT, "sh", chat.session], { on: chat.machine }).catch(() => null);
  const mode = read?.stdout.match(/"permissionMode":"([A-Za-z]+)"/)?.[1];
  return { answered: read?.code === 0, found: Boolean(read?.stdout.includes("transcript")), mode: mode ? ["--permission-mode", mode] : [] };
}

// An address or space id says its machine ("devbox/t3p"); none is this computer.
function machineOf(address) {
  const [, machine = null] = address.split("/").reverse();
  return machine;
}

// Labels name a space by its id on its own machine.
function localId(spaceId) {
  return spaceId.split("/").pop();
}

function hexId(length) {
  return Array.from({ length }, () => Math.floor(Math.random() * 16).toString(16)).join("");
}

// Claude takes only a valid UUID (version 4) as a new session's id.
function uuid() {
  const hex = hexId(32);
  const variant = "89ab"[Math.floor(Math.random() * 4)];
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-${variant}${hex.slice(17, 20)}-${hex.slice(20)}`;
}
