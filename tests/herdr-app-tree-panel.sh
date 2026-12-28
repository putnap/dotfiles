#!/usr/bin/env bash
# herdr-app's project panel (mods/tree/panel.js, said.js): while a project's main chat is focused,
# the panel tells what the project holds — the chats that need you (waiting on you, then ready for
# review), those working and those idle, with what each last said, and its chats' pull requests, changes and
# servers; with any other chat focused there is nothing to tell. What a chat last said is the
# question it waits on, else Claude's last reply, read off the end of its transcript; so are the
# worktrees it works in, the folders its commands cd into.
# Runs the modules in node with "herdr" stubbed; the transcript is read by the real shell script.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-tree-panel.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

mkdir -p "$scratch/claude/sessions" "$scratch/claude/projects/-p"
echo '{"sessionId":"s-ask","cwd":"/p"}' > "$scratch/claude/sessions/701.json"
echo '{"sessionId":"s-done","cwd":"/p"}' > "$scratch/claude/sessions/702.json"
cat > "$scratch/claude/projects/-p/s-ask.jsonl" <<'JSONL'
{"type":"assistant","message":{"content":[{"type":"text","text":"Looking at the webhooks."}]}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"AskUserQuestion","input":{"questions":[{"question":"Should Glovo get its own path too?"}]}}]}}
{"type":"user","message":{"content":"tool result"}}
JSONL
cat > "$scratch/claude/projects/-p/s-done.jsonl" <<'JSONL'
{"type":"assistant","message":{"content":[{"type":"text","text":"First reply."}]}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"ls"}}]}}
{"type":"assistant","message":{"content":[{"type":"text","text":"**Done.** The PR is up:\n\n- prices match\n- `rounding` fixed"}]}}
JSONL
cat >> "$scratch/claude/projects/-p/s-ask.jsonl" <<'JSONL'
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"cd /p-7855 && gh pr create --draft"}}]}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"cd /p && git worktree add ../p-7855"}}]}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"cd /p-7855/apps; ls"}}]}}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"cd /p-7855 && git status"}}]}}
JSONL

cat > "$scratch/herdr.mjs" <<STUB
import { execFileSync } from "node:child_process";
const store = {};
export const ran = [];
export const shared = (key) => store[key] ?? null;
export const setShared = (key, value) => { store[key] = JSON.parse(JSON.stringify(value)); };
export const run = (name, args) => ran.push([name, args]);
export const theme = () => ({});
export const openOverlay = () => null;
export const machines = () => [{ name: null }, { name: "box" }];
export const spaces = () => [];
export const terminals = () => [{ address: "box/t6", parent: "t1", labels: {} }];
export const panes = () => [];
export const now = { focused: null };
export const focused = () => now.focused;
export const notify = () => null;
export const readTextFile = async () => null;
export const appHome = () => "/app";
const nothing = () => null;
export const window = nothing, nextCommand = nothing, setAgentOrder = nothing, keys = nothing, agents = () => [], checking = nothing, home = nothing, props = nothing, closeOverlay = nothing;
export const labelled = [];
export const hc = async (args) => args[0] === "label" ? (labelled.push(args), { code: 0, stdout: "", stderr: "" }) : ({ code: 0, stdout: JSON.stringify({ foreground: { pid: { t2: 701, t3: 702 }[args[1]] } }), stderr: "" });
export const gh = { answer: null };
export const exec = async (command, args) => command === "gh" ? gh.answer : ({ code: 0, stdout: execFileSync(command, args, { encoding: "utf8", env: { ...process.env, CLAUDE_CONFIG_DIR: "$scratch/claude" } }), stderr: "" });
STUB
# Elements record the calls made on them, so a test can read what was drawn.
cat > "$scratch/gpui.mjs" <<'STUB'
export class View {}
export const Input = () => ({}), InputState = () => ({});
const element = () => {
  const drawn = { calls: [], kids: [] };
  const el = new Proxy(drawn, {
    get(target, name) {
      if (name in target || typeof name === "symbol" || name === "then") return target[name];
      if (name === "when") return (yes, then) => (yes ? then(el) : el);
      if (name === "child") return (child) => (target.kids.push(child), el);
      if (name === "children") return (children) => (target.kids.push(...children), el);
      return (...args) => (target.calls.push([name, ...args]), el);
    },
  });
  return el;
};
export const div = element, svg = element, v_flex = element, h_flex = element;
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
import { mkdirSync as mkdir, writeFileSync } from "node:fs";
const stubs = { herdr: "$scratch/herdr.mjs", "gpui-kit": "$scratch/gpui.mjs", "gpui-base": "$scratch/gpui.mjs" };
registerHooks({ resolve: (s, c, n) => stubs[s] ? { url: "file://" + stubs[s], shortCircuit: true } : n(s, c) });
const { projectRows } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/projects.js");
const panel = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/panel.js");
const { askLastSaid } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/said.js");
const { askWorkedIn, askPullRequestsMade } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/worked.js");

// Orders: its main chat t1, and t2 (waiting on you), t3 (ready), t4 (working), t5 (idle) in it;
// box/t6, a session t1 started without a tab, works too.
const agent = (address, status) => ({ address, pane: "p-" + address, space_name: "s", status, title: "chat " + address });
const chat = (address) => ({ id: "c-" + address, title: "chat " + address, machine: "box", folder: "/p", address, session: "s-" + address });
const pr = (number, state, checks = null) => ({ number, title: "PR " + number, state, checks, url: "https://gh/" + number, review: null });
// An ended chat whose project record keeps the pull requests seen for it.
const ended = { id: "c-old", title: "old chat", machine: "box", folder: "/p", session: "s-old", pullRequests: [pr(7, "open"), pr(6, "merged")] };
const orders = { id: "orders", name: "Orders", chats: [...["t1", "t2", "t3", "t4", "t5"].map(chat), ended] };
const places = {
  t1: { pullRequest: pr(9, "merged"), tops: ["/p"] },
  t2: { branch: "eng-12-webhooks", top: "/p-12", changes: { added: 40, removed: 3 }, tops: ["/p-12"] },
  t3: { pullRequest: pr(10, "open", "failing"), changedAt: 2000, tops: [] },
  t4: { pullRequest: pr(10, "open", "failing"), changedAt: 3000, tops: ["/p-12"] },
  t5: { tops: [] },
};
const placeOf = (a) => ({ machine: "box", repo: "pickitoo", branch: "main", changedAt: 1000, ...places[a.address] });
const rows = (focusedAddress) => projectRows([orders], new Set(["orders"]), {
  agents: [agent("t1", "idle"), agent("t2", "blocked"), agent("t3", "done"), agent("t4", "working"), agent("t5", "idle")],
  shells: [], strays: [{ kind: "session", key: "session:box/t6", machine: "box", terminal: "t6", address: "box/t6", parent: "t1", name: "bench", status: "working", folder: "p", tops: [] }], here: focusedAddress ? { pane: "p-" + focusedAddress } : null, placeOf,
  ready: {}, toggledStates: new Set(),
});
const ports = { "box:/p-12": [{ port: 3000, command: "node", ssh: "box" }], "box:/p": [{ port: 5173, command: "vite", ssh: "box" }] };
const portsOf = (row) => row.tops.flatMap((top) => ports[row.machine + ":" + top] ?? []);
// t5, started in /p, works in a worktree of its own with a draft pull request; the main chat t1's
// subagent in another, with an open one.
const WORKTREES = {
  t5: [{ machine: "box", top: "/p-7855", branch: "eng-7855-ci", changes: { added: 9, removed: 1 }, pullRequest: pr(12, "draft") }],
  t1: [{ machine: "box", top: "/p-agent", branch: "eng-13-archive", changes: { added: 2, removed: 0 }, pullRequest: pr(13, "open") }],
};
const worktreesOf = (row) => WORKTREES[row.address] ?? [];

const { default: Tree, runningChats } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/main.js");
const sidebar = Object.assign(Object.create(Tree.prototype), { workedIn: {} });
assert.deepEqual(sidebar.worktreesOf({ kind: "chat", chat: { id: "c-old" } }), [], "an ended chat, without an address, works in no worktree");
assert.deepEqual(Object.entries(runningChats({ rows: rows(null) })).map(([address, facts]) => [address, facts.title]),
  [["t1", "chat t1"], ["t2", "chat t2"], ["t3", "chat t3"], ["t4", "chat t4"], ["t5", "chat t5"], ["box/t6", "bench"]],
  "every chat of a folded project runs, a session without a tab too, its session to be read");
{
  // A new project's chat takes focus before Herdr sees Claude in it; its project opens once it does.
  const herdrNow = (await import("herdr")).now;
  herdrNow.focused = { pane: "p-new" };
  const history = (holdsFocus) => ({ rows: [{ kind: "project", key: "project:history", project: { id: "history" }, here: false, holdsFocus }] });
  Object.assign(sidebar, { openProject: "performance", lastFocusedPane: "p-before", tree: () => history(false) });
  sidebar.openFocusedSection(history(false));
  assert.equal(sidebar.openProject, "performance", "not yet in the tree, nothing opens");
  sidebar.openFocusedSection(history(true));
  assert.equal(sidebar.openProject, "history", "in it, its project opens, closing the one open");
  sidebar.openProject = null;
  sidebar.openFocusedSection(history(true));
  assert.equal(sidebar.openProject, null, "closed again by hand, it stays closed");
  // Focus moving on to a chat in no project folds the project open.
  const loose = { rows: [{ kind: "agent", key: "agent:t9", zone: "out", here: true }] };
  Object.assign(sidebar, { openProject: "history", tree: () => loose });
  herdrNow.focused = { pane: "p-loose" };
  sidebar.openFocusedSection(loose);
  assert.equal(sidebar.openProject, null, "focus in no project, the project open folds");
  herdrNow.focused = null;
}
const shown = (focusedAddress, before = null) => panel.projectToShow(rows(focusedAddress), before);
assert.deepEqual([shown("t1"), shown("t2", "orders"), shown(null), shown(null, "orders")], ["orders", null, null, "orders"],
  "the project whose main chat has the focus; with another chat focused, none; with the focus on no chat (a terminal beside it), the one shown before");
assert.equal(panel.panelFacts(rows("t2"), null, portsOf, {}, worktreesOf), null, "no project, nothing to tell");

const facts = panel.panelFacts(rows("t1"), "orders", portsOf, { t2: "Should Glovo get its own path too?" }, worktreesOf);
assert.equal(facts.project.name, "Orders", "its main chat's project, even folded");
assert.deepEqual(facts.counts, [{ state: "blocked", count: 1 }, { state: "working", count: 2 }, { state: "done", count: 1 }, { state: "idle", count: 1 }, { state: "ended", count: 1 }], "how many of its other chats are in each state");
assert.deepEqual(facts.needsYou.map((c) => [c.address, c.state]), [["t2", "blocked"], ["t3", "done"]], "waiting on you first, then ready for review");
assert.deepEqual([facts.needsYou[0].said, facts.needsYou[0].ticket, facts.needsYou[1].said], ["Should Glovo get its own path too?", "ENG-12", null], "with what it last said and its ticket");
assert.deepEqual(facts.working.map((c) => [c.address, c.terminal ?? null]), [["t4", null], ["box/t6", "t6"]], "a session without a tab says how to give it one");
const herdr = await import("herdr");
const { giveSpace, focusStartedChat } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/chats.js");
giveSpace(facts.working[1]);
assert.match(herdr.labelled.at(-1).join(" "), /^label box\/t6 herdr\.space=sp[0-9a-f]{32} herdr\.tab=tb[0-9a-f]{32}\$/, "opening it labels it with a space and a tab of its own, through the local hc, as its machine may have none");
assert.equal(herdr.shared("tree.started-chat"), "box/t6", "and it is focused once its pane shows");
assert.deepEqual(facts.idle.map((c) => [c.address, c.pullRequest.number]), [["t5", 12]], "and those idle, with the pull request of the worktree it works in");
assert.deepEqual(facts.pullRequests.map((p) => [p.number, p.state, p.checks]), [[10, "open", "failing"], [13, "open", null], [7, "open", null], [12, "draft", null]], "each pull request still to land once, from the worktrees chats (and the main chat's subagents) work in and those kept for ended chats too; the main chat's own merged one isn't the project's");
const madeBy = (row) => (row.address === "t4" ? ["https://gh/14"] : []);
const seen = panel.pullRequestsSeen(rows("t1"), worktreesOf, madeBy, (url) => ({ "https://gh/7": pr(7, "merged"), "https://gh/14": pr(14, "open") })[url] ?? null);
assert.deepEqual(seen["c-old"].map((p) => [p.number, p.state]), [[7, "merged"], [6, "merged"]], "a kept pull request is seen as gh last told");
assert.deepEqual(seen["c-t5"].map((p) => p.number), [12], "and one where a chat works now is seen too");
assert.deepEqual(seen["c-t4"].map((p) => p.number), [10, 14], "and one it opened, though it works on another branch now");
assert.deepEqual(seen["c-t1"].map((p) => p.number), [13], "the main chat's: its subagents' worktree's, not its own checkout's merged one");
assert.deepEqual(facts.landed.map((p) => [p.number, p.state]), [[6, "merged"]], "merged and closed ones too, kept for ended chats; the main chat's own isn't the project's");
assert.deepEqual(facts.changes.map((c) => [c.name, c.added, c.removed, c.address]), [["p-12", 40, 3, "t2"], ["p-7855", 9, 1, "t5"], ["p-agent", 2, 0, "t1"]], "each checkout's changes once");
assert.deepEqual(facts.servers.map((s) => [s.port, s.chat]), [[3000, "chat t2"]], "each server once, its chat named; the main chat's own isn't the project's");
assert.deepEqual(panel.panelChats(facts).map((c) => c.address), ["t2", "t3", "t4", "box/t6", "t5"], "the chats whose last words are read");
assert.deepEqual([panel.mainChatOf(rows("t1"), "orders"), panel.mainChatOf(rows("t1"), null)], [["t1"], []], "and where the project's main chat worked");

// One line between each part drawn: under the heading, and over the work only below chats.
const lines = (el) => (el?.calls ?? []).filter(([name]) => name === "border_b" || name === "border_t").length + (el?.kids ?? []).reduce((n, child) => n + lines(child), 0);
panel.publishPanel(facts);
assert.equal(lines(new panel.ProjectPanel().render()), 2, "chats and their work: a line under the heading, one over the work");
panel.publishPanel({ ...facts, needsYou: [], working: [], idle: [] });
assert.equal(lines(new panel.ProjectPanel().render()), 1, "only work: the heading's line alone");
const ids = (el) => [...(el?.calls ?? []).filter(([name]) => name === "id").map(([, id]) => id), ...(el?.kids ?? []).flatMap(ids)];
const landedLines = () => ids(new panel.ProjectPanel().render()).filter((id) => id === "project-panel-pr-line-6");
assert.deepEqual(landedLines(), [], "merged and closed ones start folded to their count");
herdr.setShared("tree.panel-landed-open", true);
assert.deepEqual(landedLines(), ["project-panel-pr-line-6"], "opened, they are listed");
// A pull request opens in Linear's review, asked of gh on its machine while not known yet; GitHub without one.
const drawnWith = (el, id) => el?.calls?.some(([name, value]) => name === "id" && value === id) ? el : (el?.kids ?? []).map((kid) => drawnWith(kid, id)).find(Boolean);
const click = async (id) => {
  const opened = [], spawned = [];
  const cx = { spawn: (body) => spawned.push(body(cx)), open_url: (url) => opened.push(url), stop_propagation: () => null };
  drawnWith(new panel.ProjectPanel().render(), id).calls.find(([name]) => name === "on_click")[1]({}, cx);
  await Promise.all(spawned);
  return opened;
};
const texts = (el) => (el?.kids ?? []).flatMap((kid) => typeof kid === "string" ? [kid] : texts(kid));
assert.deepEqual(texts(drawnWith(new panel.ProjectPanel().render(), "project-panel-pr-line-6")), ["#6", "PR 6"], "a landed one is its number and title, its state an icon");
assert.deepEqual(texts(drawnWith(new panel.ProjectPanel().render(), "project-panel-pr-line-10")), ["#10", "PR 10"], "so is an open one, its checks failing too");
herdr.gh.answer = { code: 0, stdout: JSON.stringify({ number: 6, title: "PR 6", state: "MERGED", url: "https://gh/6", body: "", comments: [{ body: "Review https://linear.app/team/review/pr-6-ab12" }], statusCheckRollup: [] }), stderr: "" };
assert.deepEqual(await click("project-panel-pr-line-6"), ["https://linear.app/team/review/pr-6-ab12"], "its Linear review, once Linear has commented");
herdr.gh.answer = { code: 0, stdout: JSON.stringify({ number: 6, title: "PR 6", state: "MERGED", url: "https://gh/6", body: "", comments: [], statusCheckRollup: [] }), stderr: "" };
assert.deepEqual(await click("project-panel-pr-line-6"), ["https://gh/6"], "GitHub, with no review in Linear");
panel.publishPanel(facts);
assert.equal(panel.panelWanted(facts), true, "shown while there is something to tell");
panel.togglePanel();
assert.equal(panel.panelWanted(facts), false, "folded away, it stays hidden");
panel.togglePanel();
assert.equal(panel.panelWanted(null), false);

const said = await askLastSaid(["t2", "t3", "t9"]);
assert.deepEqual(said, { t2: "Should Glovo get its own path too?", t3: "Done. The PR is up: prices match rounding fixed" },
  "the question it waits on, else its last reply as one plain line; a chat without a transcript says nothing");
assert.deepEqual(await askWorkedIn(["t2", "t3"]), { t2: ["/p-7855", "/p-7855/apps", "/p"] }, "the folders it last cd'd into, newest first, each once; one that cd'd nowhere names none");
mkdir("$scratch/claude/projects/-p/s-done/subagents", { recursive: true });
writeFileSync("$scratch/claude/projects/-p/s-done/subagents/agent-a1.jsonl", '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"cd /p/.claude/worktrees/agent-a1 && gh pr create"}}]}}\n');
assert.deepEqual(await askWorkedIn(["t3"]), { t3: ["/p/.claude/worktrees/agent-a1"] }, "and those its subagents cd'd into");
const url = (number) => "https://github.com/o/r/pull/" + number;
const gitOperation = (number, action) => JSON.stringify({ type: "user", toolUseResult: { stdout: "lint ok\n" + url(number), gitOperation: { pr: { number, url: url(number), action } } } });
const prLink = (number) => JSON.stringify({ type: "pr-link", sessionId: "s-ask", prNumber: number, prUrl: url(number), prRepository: "o/r" });
const toolResult = (text) => JSON.stringify({ type: "user", message: { content: [{ type: "tool_result", content: text }] } });
writeFileSync("$scratch/claude/projects/-p/s-ask.jsonl", [prLink(21), gitOperation(22, "created"), gitOperation(26, "edited"), gitOperation(27, "commented"), toolResult("Pushing to origin...\n✓ Created PR #23 (" + url(23) + ") for eng-1"), toolResult("see " + url(24)), JSON.stringify({ toolUseResult: { stdout: url(28) } }), prLink(21)].join("\n") + "\n", { flag: "a" });
writeFileSync("$scratch/claude/projects/-p/s-done/subagents/agent-a1.jsonl", [gitOperation(25, "created"), prLink(29)].join("\n") + "\n", { flag: "a" });
const sessions = ["s-ask", "s-done", "s-none"].map((session) => ({ machine: null, session }));
assert.deepEqual(await askPullRequestsMade(sessions), { "s-ask": [url(21), url(22), url(23)], "s-done": [url(25)] },
  "a session's pull requests, each once: those Claude Code linked to it, those it or its subagents created, a stacking tool's; not one only edited, commented on or mentioned");
console.log("ok herdr-app tree panel");
TEST
node "$scratch/test.mjs"
