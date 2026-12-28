#!/usr/bin/env bash
# herdr-app's projects (mods/tree/projects.js, chats.js), as the Claude app's: each project's header
# is its main chat, its other chats under it grouped by state; the Claudes in no project come last,
# grouped the same way. A Claude joins the project its herdr.project label names ("none": none),
# else that of whoever started it (hc run), else that of the pane focused before it opened (a key's
# new tab or split); joined, it is kept as a chat. An ended chat stays, and a click resumes its
# Claude session where it began, in the mode it last ran in. A new project starts Claude with a
# session id chosen for it, in the focused space; an agent moved into a project has its session
# read off its process, and /clear's new one is picked up. A chat says its machine and repository,
# and its checkouts are asked for its servers' ports. Chats move between projects, out of them
# (labelled so their starter doesn't take them back), and to the front as the main chat. A chat
# that never got a message has nothing to resume: a click starts it afresh, and once ended it goes;
# a new chat starts on a machine and in a repository picked from those the sidebar has seen;
# a main chat with no session known starts afresh too, so a project's header always brings one back.
# Runs the modules in node with "herdr" stubbed; the shell that reads Claude's files is real.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(cd "$(mktemp -d /tmp/herdr-app-tree-projects.XXXXXX)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT

# Claude's files: process 701 is on session s-cleared (after a /clear), begun in /p/js.
mkdir -p "$scratch/claude/sessions" "$scratch/claude/projects/-p-js"
printf '{"pid":701,"sessionId":"s-cleared","cwd":"/p/js"}' > "$scratch/claude/sessions/701.json"
printf '{"pid":702,"sessionId":"s-moved","cwd":"/p/js-fix"}' > "$scratch/claude/sessions/702.json"
printf '{"permissionMode":"default"}\n{"permissionMode":"auto"}\n' > "$scratch/claude/projects/-p-js/s-ended.jsonl"

cat > "$scratch/herdr.mjs" <<STUB
import { execFileSync } from "node:child_process";
const state = globalThis.herdrState;
export const spaces = () => state.spaces;
export const panes = () => state.panes;
export const agents = () => state.agents;
export const focused = () => state.focused ?? null;
export const machines = () => [{ name: null, layout: "ready" }];
export const terminals = () => state.terminals;
export const shared = (key) => state.shared[key] ?? null;
export const setShared = (key, value) => { state.shared[key] = JSON.parse(JSON.stringify(value)); };
export const run = (name, args) => state.ran.push([name, args]);
export const notify = (n) => state.notes.push(n);
export const openOverlay = (o) => state.overlays.push(o);
export const readTextFile = async () => state.choice;
export const appHome = () => "/app";
export const hc = async (args) => {
  state.hc.push(args);
  if (args[0] === "wait") return { code: 0, stdout: JSON.stringify({ reason: "exited" }), stderr: "" };
  if (args[0] === "get") return { code: 0, stdout: JSON.stringify({ foreground: { pid: state.pids[args[1]] } }), stderr: "" };
  return { code: 0, stdout: JSON.stringify({ address: (args.includes("--on") ? "box/" : "") + "t" + (90 + state.hc.length) }), stderr: "" };
};
export const exec = async (command, args, options = {}) => {
  state.execOn.push(options.on ?? null);
  const stdout = execFileSync(command, args, { encoding: "utf8", env: { ...process.env, CLAUDE_CONFIG_DIR: "$scratch/claude" } });
  return { code: 0, stdout, stderr: "" };
};
STUB

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
registerHooks({ resolve: (s, c, n) => s === "herdr" ? { url: "file://$scratch/herdr.mjs", shortCircuit: true } : n(s, c) });
const space = (id, folder, tabs, machine = null) => ({ id, name: id, named: false, folder, machine, tabs: tabs.map((tab) => ({ id: tab })) });
globalThis.herdrState = {
  shared: {}, ran: [], notes: [], overlays: [], choice: "", hc: [], execOn: [], pids: { t1: 701, t7: 702 },
  // work: a shell and the project's main chat t1; side: the chat t2 alone; other: a plain agent t7.
  spaces: [space("work", "/p/js", ["tab-a", "tab-b"]), space("side", "/p/js", ["tab-c"]), space("other", "/p/other", ["tab-d"])],
  panes: [
    { pane: "p0", tab: "tab-a", terminal: "t0", cwd: "/p/js" },
    { pane: "p1", tab: "tab-b", terminal: "t1", cwd: "/p/js" },
    { pane: "p2", tab: "tab-c", terminal: "t2", cwd: "/p/js-fix" },
    { pane: "p3", tab: "tab-c", terminal: "t3", cwd: "/p/js-fix" },
    { pane: "p7", tab: "tab-d", terminal: "t7", cwd: "/p/other" },
  ],
  // t3 has a tab and t4 none: both started by the chat t2; t5, started by t4, is a server in /p/other.
  terminals: [
    { address: "t3", state: "live", status: "working", parent: "t2", labels: { "herdr.tab": "tab-c" }, cwd: "/p/js-fix" },
    { address: "t4", state: "live", status: "idle", parent: "t2", labels: {}, cwd: "/p/js-fix", title: "helper" },
    { address: "t5", state: "live", status: null, parent: "t4", labels: {}, cwd: "/p/other" },
    // The main chat t1 runs a server in another worktree.
    { address: "t6", state: "live", status: null, parent: "t1", labels: {}, cwd: "/p/js-serve/apps/api" },
  ],
  agents: [
    { address: "t1", pane: "p1", tab: "tab-b", space: "work", space_name: "work", status: "idle", seq: 1, title: "plan the rework" },
    { address: "t2", pane: "p2", tab: "tab-c", space: "side", space_name: "side", status: "working", seq: 2, title: "webhooks" },
    { address: "t3", pane: "p3", tab: "tab-c", space: "side", space_name: "side", status: "blocked", seq: 3, title: "tests" },
    { address: "t7", pane: "p7", tab: "tab-d", space: "other", space_name: "other", status: "idle", seq: 4, title: "other work" },
  ],
  focused: { space: "work", pane: "p0", cwd: "/p/js" },
};
const state = globalThis.herdrState;
const checkouts = { "/p/js-serve/apps/api": { top: "/p/js-serve", repo: "/p/js/.git", linked: true, branch: "serve" }, "/p/js": { top: "/p/js", repo: "/p/js/.git", linked: false, branch: "main" }, "/p/js-fix": { top: "/p/js-fix", repo: "/p/js/.git", linked: true, branch: "eng-12-webhooks" }, "/p/other": { top: "/p/other", repo: "/p/other/.git", linked: false, branch: "main" } };
const git = { checkout: (_m, folder) => checkouts[folder] ?? null, pullRequest: () => null };
const { buildTree } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/model.js");
const projects = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/projects.js");
const chats = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/chats.js");

const chat = (id, address, session = "s-" + id) => ({ id, title: id, machine: null, folder: "/p/js", address, session });
const billing = { id: "billing", name: "Billing", chats: [chat("main", "t1"), chat("hooks", "t2"), chat("ended", "t9")] };
const empty = { id: "empty", name: "Empty", chats: [] };
const endedOpen = new Set(["state:billing:ended"]);
const drawn = (closed = new Set(), toggled = endedOpen) => buildTree(git, {}, [billing, empty], closed, toggled);
const label = (r) => r.kind === "agent" ? "agent " + r.agent.address : r.kind === "session" ? "session " + r.address : r.kind === "project" ? "project " + r.project.id : r.kind === "chat" ? "chat " + r.chat.id : r.kind === "state" ? "state " + r.label : r.kind;

const tree = drawn();
assert.deepEqual(tree.rows.map(label), ["projects", "project billing", "state Needs input", "agent t3", "state Working", "agent t2", "state Idle", "session t4", "state Ended", "chat ended", "project empty", "loose", "state Idle", "agent t7"],
  "the header is the main chat; under it the other chats and those they started, by state; then the Claudes in no project");
const header = tree.rows[1];
const endedHeading = drawn(new Set(), new Set()).rows.find((r) => r.key === "state:billing:ended");
assert.deepEqual([endedHeading.closed, endedHeading.count], [true, 1], "the ended chats are folded at first, their heading counting them");
assert.ok(!drawn(new Set(), new Set()).rows.some((r) => r.kind === "chat"), "and hidden");
assert.deepEqual([header.agent.address, header.target, header.stop], ["t1", { terminal: "t1" }, true], "a running main chat is landed on");
const hooks = tree.rows.find((r) => r.agent?.address === "t2");
assert.deepEqual([hooks.machine, hooks.repo, hooks.branch], [null, "js", "eng-12-webhooks"], "a chat says its machine, repository and branch");
assert.ok(tree.tops.some((c) => c.machine === null && c.top === "/p/js-fix"), "a chat's checkout is asked for its servers' ports");
assert.deepEqual([header.machine, header.tops], [null, ["/p/js", "/p/js-serve"]], "the header carries its main chat's checkouts: its own and its server's");
assert.ok(tree.tops.some((c) => c.top === "/p/js-serve") && tree.paths.some((p) => p.folder === "/p/js-serve/apps/api"), "a server's worktree is asked about too");
const ended = tree.rows.find((r) => r.kind === "chat");
assert.deepEqual([ended.target, ended.stop], [{ resume: "ended" }, false], "an ended chat resumes on a click, and the walk passes it");
assert.deepEqual(tree.rows.find((r) => r.project?.id === "empty").target, { newChat: "empty" }, "a project with no chat starts one");
assert.deepEqual(tree.rows.filter((r) => r.joined).map((r) => [r.address, r.zone]), [["t3", "billing"], ["t4", "billing"]], "what a chat starts joins its project");

assert.ok(hooks.tops.includes("/p/other") && tree.rows.find((r) => r.address === "t4").tops.includes("/p/other"), "a server its sub-agent started is its too, and that sub-agent's");
assert.deepEqual(["state", "count"].map((k) => tree.rows[2][k]), ["blocked", 1], "a state heading says its state and how many chats it holds");
const { machineColor } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/colors.js");
assert.notEqual(machineColor(null), machineColor("box"), "each machine has its own colour");

const foldedTree = drawn(new Set(["billing", "out"]));
assert.ok(foldedTree.tops.some((c) => c.top === "/p/other"), "a folded project's chats are still asked for their ports");
const folded = foldedTree.rows;
assert.deepEqual(folded.map(label), ["projects", "project billing", "project empty", "loose"]);
assert.deepEqual([folded[1].folded, folded[3].folded], [{ state: "blocked", label: "Needs input", count: 1 }, null],
  "folded, a section says what waits for you, else what works, with how many; nothing when all is idle");
const focusedBefore = state.focused;
state.focused = { ...focusedBefore, pane: "p2" };
const holding = drawn(new Set(["billing", "out"])).rows;
assert.deepEqual([holding[1].holdsFocus, holding[3].holdsFocus], [true, false], "folded, a project says it hides the focused chat, for the sidebar to open it");
state.focused = { ...focusedBefore, pane: "p7" };
assert.equal(drawn(new Set(["billing", "out"])).rows[3].holdsFocus, true, "and so does No project");
assert.equal(drawn(new Set()).rows[1].holdsFocus, false, "open, nothing is hidden");
state.focused = { ...focusedBefore, pane: "p1" };
assert.equal(drawn(new Set(["billing"])).rows[1].holdsFocus, true, "folded, its main chat focused, it opens to show its chats");
state.focused = { ...focusedBefore, pane: "p2" };
const heading = (toggled) => drawn(new Set(), toggled).rows.find((r) => r.key === "state:billing:working");
assert.deepEqual([heading(new Set(["state:billing:working"])).holdsFocus, heading(new Set()).holdsFocus], [true, false], "a folded state heading says it hides the focused chat too");
state.focused = focusedBefore;
state.terminals[0].labels["herdr.project"] = "none";
const working = buildTree(git, {}, [billing], new Set(["billing"]), endedOpen).rows[1].folded;
delete state.terminals[0].labels["herdr.project"];
assert.deepEqual(working, { state: "working", label: "Working", count: 1 }, "with nothing waiting, it says what is working");

// A label names the project (by its name, any case), or none, over whoever started it.
state.terminals.push({ address: "t11", state: "live", status: "working", parent: null, labels: { "herdr.project": "billing" } });
state.terminals.push({ address: "t12", state: "live", status: "working", parent: "t2", labels: { "herdr.project": "none" } });
const labelled = drawn().rows;
assert.deepEqual(["t11", "t12"].map((address) => labelled.find((r) => r.address === address).zone), ["billing", "out"], "a label puts it in its project, or in none");
state.terminals.splice(-2);

const withoutMain = buildTree(git, {}, [{ ...billing, chats: [chat("gone", "t8"), chat("hooks", "t2")] }], new Set(), endedOpen).rows[1];
assert.deepEqual([withoutMain.target, withoutMain.stop], [{ resume: "gone" }, false], "an ended main chat resumes from the header");

// Joined Claudes are kept as the project's chats.
projects.saveProjects([billing, empty]);
chats.keepJoinedChats(tree.rows);
assert.deepEqual(projects.savedProjects()[0].chats.map((c) => c.address), ["t1", "t2", "t9", "t3", "t4"], "joined, they are saved");
projects.saveProjects([]);

// A Claude a key opens joins the project of the pane focused before its own; one opened from a
// Claude in no project, or one started by another, stays where it is.
state.panes.push({ pane: "p13", tab: "tab-c", terminal: "t13", cwd: "/p/js" });
state.terminals.push({ address: "t13", state: "live", status: "idle", parent: null, labels: {} }, { address: "t14", state: "live", status: "idle", parent: "t7", labels: {} });
const hcCalls = state.hc.length;
chats.joinOpenersProject([{ address: "t13", pane: "p13" }], ["p0", "p2", "p13"], tree.rows);
chats.joinOpenersProject([{ address: "t13", pane: "p13" }], ["p7", "p13"], tree.rows);
chats.joinOpenersProject([{ address: "t14", pane: "p13" }], ["p2", "p13"], tree.rows);
assert.deepEqual(state.hc.slice(hcCalls), [["label", "t13", "herdr.project=billing"]], "opened beside a chat of Billing, it is labelled Billing's");
state.panes.pop();
state.terminals.splice(-2);

// Each running chat's terminal names its project, for the Claude in it to read; one that already
// does, and an ended one, aren't labelled again.
projects.saveProjects([billing]);
state.terminals.push({ address: "t1", state: "live", parent: null, labels: {} }, { address: "t2", state: "live", parent: null, labels: { "herdr.project": "Billing" } }, { address: "t9", state: "finished", parent: null, labels: {} });
const labelCalls = state.hc.length;
chats.labelProjectChats();
assert.deepEqual(state.hc.slice(labelCalls), [["label", "t1", "herdr.project=Billing"]], "a project's running chat is labelled with its name");
state.terminals.splice(-3);
projects.saveProjects([]);

// The store's edits.
let saved = [billing, empty];
saved = projects.moveChat(saved, billing.chats[1], "empty");
assert.deepEqual(saved.map((p) => p.chats.map((c) => c.id)), [["main", "ended"], ["hooks"]], "a chat moves to another project");
saved = projects.makeMainChat(saved, "ended");
assert.deepEqual(saved[0].chats.map((c) => c.id), ["ended", "main"], "made the main chat, it goes first");
saved = projects.moveChat(saved, billing.chats[0], null);
assert.deepEqual(saved[0].chats.map((c) => c.id), ["ended"], "out of its project");
assert.deepEqual(projects.deleteProject(saved, "billing").map((p) => p.id), ["empty"]);

// A new project: Claude in a new space of its own, in the focused folder, with a session id chosen for it.
await chats.startProject("Billing", chats.focusedPlace());
const started = state.hc.at(-1);
const session = started[started.indexOf("--session-id") + 1];
assert.match(session, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/, "Claude takes only a UUID");
assert.deepEqual(started.slice(0, 7), ["run", "--bg", "--json", "--keep", "--no-parent", "--cwd", "/p/js"]);
assert.match(started[8], /^herdr\.space=sp[0-9a-f]{32}\$/, "it opens in a new space, not as a tab of the focused one");
assert.match(started[10], /^herdr\.tab=tb[0-9a-f]{32}$/, "as a new tab");
assert.deepEqual(started.slice(11, 17), ["--", "zsh", "-lic", 'exec "\$@"', "zsh", "claude"], "through the login shell, as a person starts it");
const [made] = projects.savedProjects();
assert.deepEqual([made.name, made.chats[0].address, made.chats[0].session, made.chats[0].folder], ["Billing", "t" + (90 + state.hc.length), session, "/p/js"]);

// Taken out of its project, a running chat is labelled so its starter doesn't take it back.
chats.moveToProject(chat("hooks", "t2"), null);
assert.deepEqual(state.hc.at(-1), ["label", "t2", "herdr.project=none"]);

// Where a new chat starts is picked from every repository the sidebar has seen, by its main folder
// (a worktree's too), kept once seen; this computer's first. Picked, it opens in a new space of its
// own, even where a space is already in that folder.
const places = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/places.js");
places.rememberPlaces(tree.checkouts);
places.rememberPlaces([{ machine: "box", top: "/b/api-wt", repoTop: "/b/api", repo: "api" }]);
assert.deepEqual(places.savedPlaces().map((p) => [p.machine, p.folder, p.name]), [[null, "/p/js", "js"], [null, "/p/other", "other"], ["box", "/b/api", "api"]],
  "each repository once, by its main folder, this computer's first");
assert.equal(places.placeHolding(places.savedPlaces(), { machine: null, folder: "/p/js/.claude/worktrees/x" }), 0, "a worktree inside a repository offers that repository first");
assert.equal(places.placeHolding(places.savedPlaces(), { machine: "box", folder: "/p/js" }), -1, "the same path on another machine is another place");
const { repoColor, machineColor: machineHue } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/colors.js");
places.rememberPlaces([{ machine: "box", top: "/b/js", repoTop: "/b/js", repo: "js" }]);
assert.deepEqual([repoColor("js") === repoColor("other"), repoColor("other") === repoColor("api")], [false, false], "each repository has its own colour");
assert.equal(new Set(["js", "other", "api"].map(repoColor)).has(machineHue(null)), false, "and none is this computer's");
const apiColor = repoColor("api");
places.rememberPlaces([{ machine: "box", top: "/b/aaa", repoTop: "/b/aaa", repo: "aaa" }]);
assert.equal(repoColor("api"), apiColor, "a repository seen later doesn't change another's colour");
await chats.startChatIn(made.id, { machine: null, folder: "/p/other" });
assert.deepEqual(state.hc.at(-1).slice(5, 8), ["--cwd", "/p/other", "--label"], "a picked place: in its folder");
assert.match(state.hc.at(-1)[8], /^herdr\.space=sp[0-9a-f]{32}\$/, "in a new space, not the one already there");
assert.equal(projects.savedProjects()[0].chats.at(-1).folder, "/p/other", "and the chat joins its project");
await chats.startLooseChat({ machine: "box", folder: "/b/api" });
assert.deepEqual(state.hc.at(-1).slice(5, 9), ["--on", "box", "--cwd", "/b/api"], "a chat in no project, on the machine picked");
assert.match(state.hc.at(-1)[10], /^herdr\.space=sp[0-9a-f]{32}\$/, "no space there yet: a new one");
assert.deepEqual(state.hc.at(-1).slice(-1), ["claude"], "Claude picks its own session");
projects.saveProjects([made]);

// cmd+n and the + buttons ask the sidebar for the picker; it runs new-chat.sh in a popup with the
// repositories used, the one near first, and starts what was asked where it was picked.
chats.askPlace({ start: "loose", title: "New chat" }, { machine: "box", folder: "/b/api/src" });
assert.deepEqual(state.ran.at(-1), ["tree.pick-place", undefined], "the sidebar is asked to run the picker");
state.choice = "box\t/b/api\n";
await chats.pickPlace();
const pickerAt = state.hc.findLastIndex((args) => args.includes("/app/mods/tree/new-chat.sh"));
const picker = state.hc[pickerAt];
assert.deepEqual(picker.slice(5, 8), ["bash", "/app/mods/tree/new-chat.sh", "/tmp/herdr-app-tree-new-chat.choice"]);
assert.deepEqual(picker.slice(8, 10), ["box", "New chat"], "it offers the machine you are on first");
assert.equal(picker[10].split("\n")[0], "box\t/b/api", "and the repository you are in");
assert.deepEqual(state.overlays.at(-1).layout.children.map((block) => block.content.terminal ?? block.content.props.terminal), ["t" + (90 + pickerAt + 1), "t" + (90 + pickerAt + 1)], "in a popup over the window, which ends it when dismissed");
assert.ok(!state.ran.some(([name, args]) => name === "pane.focus" && args.terminal === "t" + (90 + pickerAt + 1)), "the popup takes the keyboard itself: pane.focus can't reach it");
assert.deepEqual(state.hc[pickerAt + 1].slice(0, 2), ["wait", "t" + (90 + pickerAt + 1)], "which it waits out");
assert.deepEqual(state.hc.at(-1).slice(5, 9), ["--on", "box", "--cwd", "/b/api"], "then Claude starts where it was picked");
state.choice = "";
const before = state.hc.length;
await chats.pickPlace();
assert.deepEqual(state.hc.slice(before).map((args) => args[0]), ["run", "wait"], "esc: nothing starts");

// A plain agent moved in: its session and where it began are read off its process.
chats.moveToProject(chats.chatOfAgent(state.agents[3]), made.id);
await new Promise((resolve) => setTimeout(resolve, 200));
const moved = projects.savedProjects()[0].chats[1];
assert.deepEqual([moved.address, moved.session, moved.folder], ["t7", "s-moved", "/p/js-fix"], "a moved agent's session is read");

// A running chat's /clear and title are picked up; an ended one is resumed where it began.
saveWith([{ ...made, chats: [chat("main", "t1", "s-old"), { ...chat("ended", "t9", "s-ended"), machine: "box" }] }]);
await chats.rememberRunningChats({ t1: { title: "plan the rework", space: "side" } });
const [main, gone] = projects.savedProjects()[0].chats;
assert.deepEqual([main.session, main.title, main.space], ["s-cleared", "plan the rework", "side"], "/clear's session, the title and the space are remembered");
saveWith([{ ...made, chats: [{ ...main, address: "t60" }] }]);
await chats.resumeChat(main.id);
assert.equal(state.hc.at(-1)[8], "herdr.space=side", "an ended chat comes back in the space it last ran in");
saveWith([{ ...made, chats: [{ ...main, address: "t60", space: "gone" }, { ...chat("ended", "t9", "s-ended"), machine: "box" }] }]);
await chats.resumeChat(main.id);
assert.match(state.hc.at(-1)[8], /^herdr\.space=sp[0-9a-f]{32}\$/, "its space gone, it opens a new one of its own, not the focused one");
await chats.resumeChat("ended");
const resumed = state.hc.at(-1);
assert.deepEqual(resumed.slice(5, 9), ["--on", "box", "--cwd", "/p/js"], "on its machine, in its folder");
assert.deepEqual(resumed.slice(-5), ["claude", "--resume", "s-ended", "--permission-mode", "auto"], "its session, in the mode it last ran in");
assert.equal(state.execOn.at(-1), "box", "the mode is read on its machine");
assert.equal(projects.savedProjects()[0].chats[1].address, "box/t" + (90 + state.hc.length), "it runs at its new address");
const resumedAt = "box/t" + (90 + state.hc.length);
chats.focusStartedChat();
assert.notDeepEqual(state.ran.at(-1), ["pane.focus", { terminal: resumedAt }], "Herdr has no pane for it yet: it isn't focused yet");
state.panes.push({ pane: "p-started", tab: "tab-new", terminal: resumedAt, cwd: "/p/js" });
chats.focusStartedChat();
assert.deepEqual(state.ran.at(-1), ["pane.focus", { terminal: resumedAt }], "once its pane shows, it is focused, in its own tab");
chats.focusStartedChat();
assert.equal(state.ran.filter(([name, args]) => name === "pane.focus" && args.terminal === resumedAt).length, 1, "only once");
state.panes.pop();

// A chat that never got a message has no transcript: a click starts it afresh under its id, and
// once it has ended it leaves its project, unless it is the main chat.
saveWith([{ ...made, chats: [chat("main", "t70", "s-empty-main"), chat("empty", "t71", "s-empty"), chat("ended", "t72", "s-ended")] }]);
await chats.resumeChat("empty");
assert.deepEqual(state.hc.at(-1).slice(-3), ["claude", "--session-id", "s-empty"], "an empty chat starts afresh under its id");
saveWith([{ ...made, chats: [chat("main", "t70", null)] }]);
await chats.resumeChat("main");
const fresh = state.hc.at(-1);
assert.deepEqual(fresh.slice(-3, -1), ["claude", "--session-id"], "a main chat whose session was never read comes back as a new one");
assert.equal(projects.savedProjects()[0].chats[0].session, fresh.at(-1), "under the id it was given");
saveWith([{ ...made, chats: [chat("main", "t70", "s-empty-main"), chat("empty", "t71", "s-empty"), chat("ended", "t72", "s-ended"), chat("starting", "t73", "s-new")] }]);
state.terminals.push({ address: "t73", state: "live", status: null, parent: null, labels: {} });
await chats.forgetEmptyChats({});
assert.deepEqual(projects.savedProjects()[0].chats.map((c) => c.id), ["main", "ended", "starting"], "an ended empty chat leaves; the main chat, one with a transcript and one still starting stay");

function saveWith(list) { projects.saveProjects(list); }
// A space with no agent in it is a shell's row, under No project's Shells, folded at first;
// cmd+shift+n starts one: a login shell in a space of its own, in the folder picked.
{
  state.spaces.push(space("scratch", "/p/lab/run", ["tab-e"], "box"));
  state.panes.push({ pane: "p8", tab: "tab-e", terminal: "t8", cwd: "/p/lab/run" });
  const focusedBefore = state.focused;
  state.focused = { space: "scratch", pane: "p8", cwd: "/p/lab/run" };
  const shellsHeading = drawn(new Set(), new Set()).rows.find((r) => r.key === "state:out:shell");
  assert.deepEqual([shellsHeading.label, shellsHeading.count, shellsHeading.closed, shellsHeading.holdsFocus], ["Shells", 1, true, true], "folded at first, it says it hides the focused shell");
  const shell = drawn(new Set(), new Set(["state:out:shell"])).rows.at(-1);
  assert.deepEqual([shell.kind, shell.name, shell.machine, shell.folder, shell.here, shell.target], ["shell", "scratch", "box", "run", true, { space: "scratch" }], "unfolded, the shell's space by name, machine and folder; a click goes there");
  assert.equal(drawn(new Set(["out"]), new Set()).rows.find((r) => r.kind === "loose").holdsFocus, true, "a folded No project opens for it too");
  state.focused = focusedBefore;
  state.spaces.pop();
  state.panes.pop();
  await chats.startShell({ machine: "box", folder: "/p/lab/run" });
  const started = state.hc.at(-1);
  assert.deepEqual([...started.slice(5, 9), ...started.slice(-3)], ["--on", "box", "--cwd", "/p/lab/run", "--", "zsh", "-l"], "a login shell, on the machine and in the folder picked");
  assert.match(started[10], /^herdr\.space=sp[0-9a-f]{32}\$/, "in a space of its own");
}

// Every pull request seen for a chat is kept, its latest facts over the kept ones.
{
  const keptPr = (number, state) => ({ number, title: "PR " + number, state, checks: null, url: "https://gh/" + number, review: null });
  const before = [{ id: "p", name: "P", chats: [{ id: "a", pullRequests: [keptPr(1, "open"), keptPr(2, "open")] }, { id: "b" }] }];
  const after = projects.rememberPullRequests(before, { a: [keptPr(2, "merged"), keptPr(3, "draft")] });
  assert.deepEqual(after[0].chats[0].pullRequests.map((p) => [p.number, p.state]), [[1, "open"], [2, "merged"], [3, "draft"]], "kept, updated and added");
  assert.deepEqual(after[0].chats[1], { id: "b" }, "a chat with none seen is left as it was");
  assert.deepEqual(projects.rememberPullRequests(after, { a: [keptPr(2, "merged"), keptPr(3, "draft")] }), after, "seen again, nothing changes");
  const twice = projects.rememberPullRequests(before, { a: [keptPr(1, "open"), keptPr(1, "merged")] });
  assert.deepEqual(twice[0].chats[0].pullRequests.map((p) => [p.number, p.state]), [[2, "open"], [1, "merged"]], "seen twice in a minute, kept once, as last seen");
  // Your open pull requests that no project's chat made or kept are shown apart.
  const mine = [1, 3, 4, 5].map((n) => ({ number: n, title: "PR " + n, url: "https://gh/" + n }));
  const withSession = [{ id: "p", name: "P", chats: [{ id: "a", session: "s-a", pullRequests: [keptPr(1, "open")] }, { id: "b", session: "s-b" }] }];
  assert.deepEqual(projects.pullRequestsInNoProject(mine, withSession, { "s-b": ["https://gh/3"], "s-other": ["https://gh/4"] }).map((p) => p.number), [4, 5],
    "kept for a chat or made by one is in a project; one made in a session no project has, or by none, isn't");
}
console.log("ok herdr-app tree projects");
TEST
node "$scratch/test.mjs"
