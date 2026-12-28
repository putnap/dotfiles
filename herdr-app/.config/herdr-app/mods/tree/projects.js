// Projects, as the Claude app's: a project is a main chat and the chats beside it, each a Claude
// session that stays listed once it ends, so a click brings it back. Every Claude is in a project
// or in none, and each section groups its chats by state, newest first, as t3code's sidebar.
import { shared, setShared, terminals } from "herdr";
import { isReady } from "./ready.js";

const STORE = "tree.projects";

// [{ id, name, chats: [{ id, title, machine, folder, address, session, space, pullRequests }] }], kept
// across restarts; pullRequests: every one seen for the chat, { number, title, state, checks, url, review }.
// A project's first chat is its main chat; address and space are where it last ran.
export function savedProjects() {
  const saved = shared(STORE);
  return Array.isArray(saved?.projects) ? saved.projects : [];
}

export function saveProjects(projects) {
  setShared(STORE, { projects });
}

export function newChat({ title, machine, folder, address, session }) {
  return { id: newId("ch"), title, machine, folder, address, session };
}

export function addProject(projects, name, mainChat) {
  return [...projects, { id: newId("pr"), name, chats: [mainChat] }];
}

export function renameProject(projects, projectId, name) {
  return projects.map((project) => (project.id === projectId ? { ...project, name } : project));
}

// Its running chats go back to the tree; the ended ones are let go (`claude --resume` still has them).
export function deleteProject(projects, projectId) {
  return projects.filter((project) => project.id !== projectId);
}

// Last into a project, or out of every project with a null projectId.
export function moveChat(projects, chat, projectId) {
  const without = projects.map((project) => ({ ...project, chats: project.chats.filter((c) => c.id !== chat.id) }));
  return without.map((project) => (project.id === projectId ? { ...project, chats: [...project.chats, chat] } : project));
}

export function makeMainChat(projects, chatId) {
  const first = (chats) => [...chats.filter((c) => c.id === chatId), ...chats.filter((c) => c.id !== chatId)];
  return projects.map((project) => ({ ...project, chats: first(project.chats) }));
}

export function updateChat(projects, chatId, facts) {
  return projects.map((project) => ({ ...project, chats: project.chats.map((c) => (c.id === chatId ? { ...c, ...facts } : c)) }));
}

// What the running chats are now: Claude's session (/clear starts another), where it began, its
// title and space. factsOf: { address: { session, folder, title, space } }.
export function rememberChats(projects, factsOf) {
  const remembered = (chat) => ({ ...chat, ...(factsOf[chat.address] ?? {}) });
  return projects.map((project) => ({ ...project, chats: project.chats.map(remembered) }));
}

// Your open pull requests (mine, the Reviews shelf's) that no project's chat made or was seen
// working on, so none goes untraced. madeBySession: { session: [url] } (worked.js).
export function pullRequestsInNoProject(mine, projects, madeBySession) {
  const chats = projects.flatMap((project) => project.chats);
  const kept = chats.flatMap((chat) => (chat.pullRequests ?? []).map((pr) => pr.url));
  const made = chats.flatMap((chat) => madeBySession[chat.session] ?? []);
  const claimed = new Set([...kept, ...made]);
  return mine.filter((pr) => !claimed.has(pr.url));
}

// Each pull request seen for a chat is kept, its latest facts over what was kept, so a chat that
// ended or moved on to another branch still has it. seenOf: { chatId: [pullRequest] }.
export function rememberPullRequests(projects, seenOf) {
  const remembered = (chat) => {
    const seen = lastOfEach(seenOf[chat.id] ?? []).map(({ number, title, state, checks, url, review }) => ({ number, title, state, checks: checks ?? null, url, review: review ?? null }));
    if (seen.length === 0) return chat;
    const kept = (chat.pullRequests ?? []).filter((pr) => !seen.some((s) => s.url === pr.url));
    return { ...chat, pullRequests: [...kept, ...seen] };
  };
  return projects.map((project) => ({ ...project, chats: project.chats.map(remembered) }));
}

// One per url, the last seen of each: one seen where a chat works now comes after the kept one.
function lastOfEach(pullRequests) {
  return pullRequests.filter((pr, i) => !pullRequests.slice(i + 1).some((later) => later.url === pr.url));
}

export function findChat(projects, chatId) {
  for (const project of projects) {
    const chat = project.chats.find((c) => c.id === chatId);
    if (chat) return { project, chat };
  }
  return null;
}

// The sidebar's rows: its header, each project, then the Claudes in none, each section's chats
// grouped by state as the Claude app's. Every row says which drop zone it is in (zone).
// context: { agents, strays, shells, here, placeOf, ready, toggledStates }: shells the spaces with no
// agent in them (model.js), placeOf(agent) where it works (model.js), ready which are ready for review
// (ready.js), toggledStates the state headings folded, or unfolded, against their default (FOLDED_AT_FIRST).
export function projectRows(projects, closedProjects, context) {
  const live = liveRows(context);
  const saved = new Set(projects.flatMap((project) => project.chats.map((chat) => chat.address)).filter(Boolean));
  const byAddress = Object.fromEntries(terminals().map((t) => [t.address, t]));
  const joining = live.filter((row) => !saved.has(row.address));
  const joinedTo = (projectId) => joining.filter((row) => joinedProject(row.address, projects, byAddress, 0) === projectId);
  return [
    { kind: "projects", key: "projects", stop: false, zone: null },
    ...projects.flatMap((project) => projectSection(project, closedProjects.has(project.id), live, joinedTo(project.id), context.toggledStates)),
    ...looseSection(joinedTo(null), context.shells, closedProjects.has(NO_PROJECT), context.toggledStates),
  ];
}

// The zone, and the folded section's key, of the Claudes in no project.
export const NO_PROJECT = "out";

// A Claude that isn't saved in a project goes by this label on its terminal: a project's name, or
// "none". Without it, it is in the project of whoever started it (hc run from a chat).
export const PROJECT_LABEL = "herdr.project";
const MOST_STARTERS = 10;

// Claude desktop's groups, most urgent first; an ended chat is the last.
export const STATES = [
  ["blocked", "Needs input"],
  ["working", "Working"],
  ["done", "Ready for review"],
  ["idle", "Idle"],
  ["ended", "Ended"],
];

// Every Claude running, with a tab (agents) or without (strays), as a row, in its state.
function liveRows({ agents, strays, here, placeOf, ready }) {
  const agentRows = agents.map((agent) => ({ kind: "agent", key: `agent:${agent.address}`, stop: true, address: agent.address, agent, spaceName: agent.space_name, ...placeOf(agent), here: agent.pane === here?.pane, target: { terminal: agent.address } }));
  return [...agentRows, ...strays].map((row) => ({ ...row, state: liveState(row.agent?.status ?? row.status, ready[row.address]) }));
}

// Herdr's status, but with "done" (ready for review) kept as ready.js says.
function liveState(status, readyEntry) {
  if (status === "working" || status === "blocked") return status;
  return isReady(readyEntry, status) ? "done" : "idle";
}

// The project a Claude no project saved is in: the one its label names, else its starter's.
function joinedProject(address, projects, byAddress, depth) {
  const saved = projects.find((project) => project.chats.some((chat) => chat.address === address));
  if (saved) return saved.id;
  const terminal = byAddress[address];
  const label = terminal?.labels?.[PROJECT_LABEL];
  if (label) return projectNamed(projects, label);
  if (!terminal?.parent || depth >= MOST_STARTERS) return null;
  return joinedProject(terminal.parent, projects, byAddress, depth + 1);
}

function projectNamed(projects, name) {
  const wanted = name.trim().toLowerCase();
  return projects.find((project) => project.id === name || project.name.trim().toLowerCase() === wanted)?.id ?? null;
}

// The header is the main chat: it lands there, or brings it back, or starts one in a project left
// without chats. A project has no place of its own, so it says none. Closed, it says what it hides (folded).
// A Claude that joined (joined) is kept as a chat on the next minute's refresh (chats.js).
// Closed, holdsFocus says the focused chat, its main chat too, is in it, for the sidebar to open it.
// main and inside, its rows however folded, are what the project panel (panel.js) tells about.
function projectSection(project, closed, live, joined, toggledStates) {
  const chatRow = (chat) => {
    const row = chat.address ? live.find((r) => r.address === chat.address) : null;
    return row ? { ...row, chat, projectId: project.id } : { kind: "chat", key: `chat:${chat.id}`, stop: false, chat, projectId: project.id, target: { resume: chat.id } };
  };
  const [main, ...others] = project.chats.map(chatRow);
  const inside = [...others, ...joined.map((row) => ({ ...row, chat: joinedChat(row), projectId: project.id, joined: true }))];
  const header = {
    kind: "project", key: `project:${project.id}`, project, closed,
    chat: main?.chat ?? null, agent: main?.agent ?? null,
    machine: main?.machine ?? null, tops: main?.tops ?? [],
    state: main?.state ?? null, stop: Boolean(main?.agent), here: Boolean(main?.here),
    folded: closed ? foldedState(inside) : null, holdsFocus: closed && Boolean(main?.here || inside.some((row) => row.here)),
    main: main ?? null, inside,
    target: main ? main.target ?? { terminal: main.address } : { newChat: project.id },
  };
  return [header, ...(closed ? [] : byState(inside, project.id, toggledStates))].map((row) => ({ ...row, zone: project.id }));
}

// No project's chats, then its shells under a heading of their own, after the states.
function looseSection(rows, shells, closed, toggledStates) {
  const header = { kind: "loose", key: "loose", stop: false, closed, folded: closed ? foldedState(rows) : null, holdsFocus: closed && [...rows, ...shells].some((row) => row.here) };
  const inside = closed ? [] : [...byState(rows, NO_PROJECT, toggledStates), ...shellsGroup(shells, toggledStates)];
  return [header, ...inside].map((row) => ({ ...row, zone: NO_PROJECT }));
}

// Ended chats are kept out of the way, as Claude desktop's resolved ones, and so are shells.
const FOLDED_AT_FIRST = new Set(["ended", "shell"]);

function shellsGroup(shells, toggledStates) {
  const key = `state:${NO_PROJECT}:shell`;
  const closed = FOLDED_AT_FIRST.has("shell") !== toggledStates.has(key);
  const heading = { kind: "state", key, stop: false, state: "shell", label: "Shells", count: shells.length, closed, holdsFocus: closed && shells.some((row) => row.here) };
  return shells.length > 0 ? [heading, ...(closed ? [] : shells)] : [];
}

function byState(rows, sectionId, toggledStates) {
  return STATES.flatMap(([state, label]) => {
    const inState = rows.filter((row) => stateOf(row) === state).sort((a, b) => (b.changedAt ?? 0) - (a.changedAt ?? 0));
    const key = `state:${sectionId}:${state}`;
    const closed = FOLDED_AT_FIRST.has(state) !== toggledStates.has(key);
    const heading = { kind: "state", key, stop: false, state, label, count: inState.length, closed, holdsFocus: closed && inState.some((row) => row.here) };
    return inState.length > 0 ? [heading, ...(closed ? [] : inState)] : [];
  });
}

export function stateOf(row) {
  return row.kind === "chat" ? "ended" : row.state;
}

// A joined Claude's chat, under an id its address keeps the same until it is saved.
function joinedChat(row) {
  return { id: `joined:${row.address}`, title: row.agent?.title || row.name, machine: row.machine ?? null, folder: row.folder ?? "", address: row.address, session: null };
}

// What a folded section says: what waits for you first (needs input, then ready for review), else
// what is working, with how many; nothing when all is idle or ended.
const FOLDED_STATES = ["blocked", "done", "working"];

function foldedState(rows) {
  const state = FOLDED_STATES.find((s) => rows.some((row) => stateOf(row) === s));
  const label = STATES.find(([s]) => s === state)?.[1];
  return state ? { state, label, count: rows.filter((row) => stateOf(row) === state).length } : null;
}

function newId(prefix) {
  return `${prefix}${Array.from({ length: 16 }, () => Math.floor(Math.random() * 16).toString(16)).join("")}`;
}
