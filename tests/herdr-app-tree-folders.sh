#!/usr/bin/env bash
# herdr-app's sidebar (mods/tree/model.js) with no projects: every Claude is in "No project",
# grouped by state as Claude desktop's (Needs input, Working, ...), the newest first in each, and
# says its machine, repository and branch itself; repositories are no rows. A Claude no tab shows
# (hc run, even by another agent) is listed too; a shell, a server and a finished one aren't.
# Worktree spaces still take their repository's colour (folderOf). The shell key steps from an
# agent through its checkout's shells and back to the agent it left; a checkout with no shell gets
# a new tab, and one with no agent goes round its shells. An agent goes by the name a person gave
# its pane or tab, else by what it was first asked when it has no title of its own, else by its
# terminal's title, and its machine in the inbox.
# Runs the model in node with the "herdr" module stubbed by the spaces and panes below.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-tree.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/herdr.mjs" <<'STUB'
const state = globalThis.herdrState;
export const spaces = () => state.spaces;
export const panes = () => state.panes;
export const agents = () => state.agents;
export const focused = () => state.focused ?? null;
export const machines = () => state.machines;
export const terminals = () => state.terminals;
export const exec = async () => ({ code: 1, stdout: "", stderr: "" });
export const shared = () => null;
export const setShared = () => null;
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
registerHooks({
  resolve: (specifier, context, next) => specifier === "herdr" ? { url: "file://$scratch/herdr.mjs", shortCircuit: true } : next(specifier, context),
});
const other = "/p/other", js = "/p/js", goLive = "/p/js-go-live", refactor = "/p/js-refactor", unmakaronin = "/p/js-unmakaronin", review = "/p/js-review";
const space = (id, folder, tab, machine = null) => ({ id, name: id, named: false, folder, machine, tabs: [{ id: tab }] });
globalThis.herdrState = {
  // spare is connected with no space on it yet.
  machines: [{ name: null, layout: "ready" }, { name: "lab", layout: "ready" }, { name: "spare", layout: "ready" }],
  // lab: the same path on another machine, with an agent that needs you.
  // main: a shell in js and an agent in the refactor worktree; goLive: made in js-go-live, its shell now in js; wt: a worktree's agent.
  // The lab's tab and the review agent's pane were named by hand.
  // main's second tab runs a script in the refactor worktree, beside the agent of its first tab.
  spaces: [{ ...space("main", js, "t-main"), tabs: [{ id: "t-main" }, { id: "t-script", name: "Cleanup" }] }, space("goLive", goLive, "t-go"), { ...space("wt", unmakaronin, "t-wt"), tabs: [{ id: "t-wt", changed_at: 200 }] }, { ...space("review", review, "t-rv"), tabs: [{ id: "t-rv", changed_at: 100 }] }, space("solo", other, "t-solo"), space("solo2", other, "t-solo2"), { ...space("lab", js, "t-lab", "lab"), tabs: [{ id: "t-lab", name: "JIT", named: true }] }],
  panes: [
    { pane: "p0", tab: "t-main", terminal: "t0", cwd: js },
    { pane: "p1", tab: "t-main", terminal: "t1", cwd: refactor },
    { pane: "p2", tab: "t-go", terminal: "t2", cwd: js },
    { pane: "p3", tab: "t-wt", terminal: "t3", cwd: unmakaronin },
    { pane: "p4", tab: "t-rv", terminal: "t4", cwd: review },
    { pane: "p5", tab: "t-rv", terminal: "t5", cwd: refactor },
    { pane: "p6", tab: "t-lab", terminal: "lab/t6", cwd: js },
    // solo owns its folder with one shell tab; solo2's agent is the folder's only other row.
    { pane: "p9", tab: "t-solo", terminal: "t9", cwd: other },
    { pane: "p10", tab: "t-solo2", terminal: "t10", cwd: other },
    { pane: "p7", tab: "t-script", terminal: "t7", cwd: refactor },
    { pane: "p8", tab: "t-script", terminal: "t8", cwd: refactor },
  ],
  terminals: [
    { address: "lab/t20", name: "eng-1-fix", state: "live", status: "working", parent: null, labels: { where: "x" }, cwd: "/p/js-fix", title: "Claude Code" },
    { address: "t21", state: "live", status: "error", parent: null, labels: {}, cwd: other, title: "Claude Code" },
    { address: "t22", state: "live", status: "working", parent: "t1", labels: {}, cwd: js },
    { address: "t23", state: "live", status: null, parent: null, labels: {}, cwd: js },
    { address: "t25", name: "dev-server", state: "live", status: null, parent: "t22", labels: {}, cwd: js },
    { address: "lab/t26", name: "lab-server", state: "live", status: null, parent: "lab/t6", labels: {}, cwd: js },
    { address: "t24", state: "exited", status: "done", parent: null, labels: {}, cwd: js },
    { address: "t1", state: "live", status: "working", parent: null, labels: { "herdr.space": "main", "herdr.tab": "t-main" }, cwd: refactor },
  ],
  agents: [
    { address: "t1", pane: "p1", space: "main", status: "working", seq: 1, title: "refactor sends" },
    { address: "t3", pane: "p3", space: "wt", status: "working", seq: 2 },
    { address: "t5", pane: "p5", tab: "t-rv", space: "review", status: "working", seq: 3, title: "Claude Code", pane_name: "api" },
    { address: "t10", pane: "p10", tab: "t-solo2", space: "solo2", status: "working", seq: 5, title: "x" },
    { address: "lab/t6", pane: "p6", tab: "t-lab", space: "lab", status: "blocked", seq: 4, title: "Claude Code" },
  ],
};
const checkouts = {
  [js]: { top: js, repo: js + "/.git", linked: false, branch: "main" },
  [refactor]: { top: refactor, repo: js + "/.git", linked: true, branch: "eng-5-refactor" },
  [goLive]: { top: goLive, repo: js + "/.git", linked: true, branch: "go-live" },
  [unmakaronin]: { top: unmakaronin, repo: js + "/.git", linked: true, branch: "unmakaronin" },
  [other]: { top: other, repo: other + "/.git", linked: false, branch: "main" },
  [review]: { top: review, repo: js + "/.git", linked: true, branch: "review" },
};
const git = { checkout: (_m, folder) => checkouts[folder] ?? null, pullRequest: () => null };
const { buildTree } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/model.js");
const tree = buildTree(git, { "lab/t6": "never shown", t3: "fix the sync" }, [], new Set(), new Set());
const rows = tree.rows.map((r) => r.kind === "agent" ? "agent " + r.agent.address : r.kind === "session" ? "session " + r.address : r.kind === "state" ? "state " + r.label : r.kind);
// Its spaces with only shells in them fold under Shells, last.
const want = ["projects", "loose", "state Needs input", "agent lab/t6", "session t21", "state Working", "agent t3", "agent t5", "agent t1", "agent t10", "session lab/t20", "session t22", "state Shells"];
if (JSON.stringify(rows) !== JSON.stringify(want)) {
  console.error("FAIL: rows were", rows, "wanted", want);
  process.exit(1);
}
// A new chat's space, its Claude still starting (Herdr doesn't call it an agent yet), isn't a shell.
const shellCount = (t) => t.rows.find((r) => r.key === "state:out:shell").count;
const state = globalThis.herdrState;
state.spaces.push(space("starting", other, "t-start"));
state.panes.push({ pane: "p30", tab: "t-start", terminal: "t30", cwd: other });
state.terminals.push({ address: "t30", state: "live", status: null, parent: null, labels: {}, cwd: other, argv: ["zsh", "-lic", 'exec "\$@"', "zsh", "claude"] });
const startingShells = shellCount(buildTree(git, {}, [], new Set(), new Set()));
state.spaces.pop(); state.panes.pop(); state.terminals.pop();
if (startingShells !== shellCount(tree)) {
  console.error("FAIL: with a Claude starting in a space of its own, Shells counted", startingShells, "wanted", shellCount(tree));
  process.exit(1);
}
const place = (address) => { const r = tree.rows.find((x) => x.agent?.address === address); return [r.machine, r.repo, r.branch]; };
if (JSON.stringify([place("t1"), place("lab/t6")]) !== JSON.stringify([[null, "js", "eng-5-refactor"], ["lab", "js", "main"]])) {
  console.error("FAIL: the chats' places were", place("t1"), place("lab/t6"), "wanted each with its machine, repository and branch");
  process.exit(1);
}
const colours = ["goLive", "wt", "review", "solo2", "lab"].map((id) => tree.folderOf[id].id);
if (JSON.stringify(colours) !== JSON.stringify(["main", "main", "main", "solo", "lab"])) {
  console.error("FAIL: spaces took the colours of", colours, "wanted a worktree's its repository's, another machine's its own");
  process.exit(1);
}
const session = tree.rows.find((r) => r.key === "session:lab/t20");
const failed = tree.rows.find((r) => r.key === "session:t21");
if (session.machine !== "lab" || session.terminal !== "t20" || session.folder !== "js-fix" || failed.machine !== null || failed.status !== "blocked") {
  console.error("FAIL: the sessions without a tab were", session, failed, "wanted each with its machine, its address there and its folder, an error as blocked");
  process.exit(1);
}
const shellsOf = (top) => tree.checkouts.find((c) => c.top === top && c.machine === null).shells.map((shell) => [shell.pane, shell.name]);
const shells = [shellsOf(js), shellsOf(refactor), shellsOf(unmakaronin)];
const wantShells = [[["p0", "tab 1"], ["p2", "tab 1"]], [["p7", "Cleanup"]], []];
if (JSON.stringify(shells) !== JSON.stringify(wantShells)) {
  console.error("FAIL: the rows' shells were", JSON.stringify(shells), "wanted", JSON.stringify(wantShells));
  process.exit(1);
}
const inbox = tree.inbox.map((r) => [r.agent.address, r.machine, r.target.giveSpace?.address ?? null]);
if (JSON.stringify(inbox) !== JSON.stringify([["lab/t6", "lab", null], ["t21", null, "t21"]])) {
  console.error("FAIL: the inbox was", inbox, "wanted the lab's agent with its machine, then the session without a tab waiting on you, a click giving it a space");
  process.exit(1);
}
const titles = Object.fromEntries([...tree.rows, ...tree.inbox].filter((r) => r.agent).map((r) => [r.agent.address, r.agent.title]));
if (titles.t1 !== "refactor sends" || titles.t5 !== "api" || titles["lab/t6"] !== "JIT" || titles.t3 !== "fix the sync") {
  console.error("FAIL: agent titles were", titles, "wanted a pane or tab named by hand over the first prompt, and that over the terminal's title");
  process.exit(1);
}
// shift+up/down walk the tree's rows as drawn and wrap at both ends; the inbox, whose agents are
// tree rows too, is left to its own keys.
const { nextStop } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/model.js");
const walkRows = ["a", "b", "c"].map((key) => ({ key, stop: true, here: key === "c" }));
const walked = [nextStop(walkRows, null, 1).key, nextStop(walkRows, { key: "a" }, -1).key, nextStop(walkRows, { key: "a" }, 1).key];
if (JSON.stringify(walked) !== JSON.stringify(["a", "c", "b"])) {
  console.error("FAIL: the walk went", walked, "wanted round to the top, round to the bottom, then the next row");
  process.exit(1);
}
// The shell key: from an agent to its checkout's shell, from the last shell back to the agent it
// left, and a new tab in the checkout's folder when it has no shell yet.
const { shellStop } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/model.js");
const shellFrom = (pane, leftAgent) => {
  globalThis.herdrState.focused = { pane, space: "main" };
  return JSON.stringify(shellStop(buildTree(git, {}, [], new Set(), new Set()).checkouts, leftAgent));
};
const steps = [shellFrom("p1", null), shellFrom("p7", "t5"), shellFrom("p7", null), shellFrom("p3", null), shellFrom("p0", null), shellFrom("p2", null)];
const wantSteps = ['{"pane":"p7"}', '{"terminal":"t5"}', '{"terminal":"t1"}', '{"newTab":{"space":"wt","folder":"/p/js-unmakaronin"}}', '{"pane":"p2"}', '{"pane":"p0"}'];
if (JSON.stringify(steps) !== JSON.stringify(wantSteps)) {
  console.error("FAIL: the shell key went", steps, "wanted", wantSteps);
  process.exit(1);
}
console.log("ok herdr-app tree no project");
TEST
node "$scratch/test.mjs"
