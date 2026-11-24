#!/usr/bin/env bash
# herdr-app's Linear hub (mods/linear-hub), driven the way the app drives it: the view is made,
# keys are pressed, and what it shows is read back. Node runs the mod with "herdr" and the gpui
# modules stubbed: `security` is an in-memory keychain, gh, git and curl answer from the test,
# fetch answers as Linear would, and every other command runs for real (the sign-in listener
# too).
#
# Signed out, My issues asks for the sign-in even after Reviews loaded (it used to show an
# empty list). Enter signs in: the redirect lands on the real local listener, the code is
# traded with the PKCE verifier, the tokens go to the keychain and an expiring one is
# refreshed. Then the vim keys: digits for tabs, saved views, the preview, what is under way for
# an issue in herdr, the filter with smartcase and n, the workspace lookup, `:` commands,
# reading an issue with its comments and images, the status menu with a move shown before
# Linear answers, repeated with . and undone with u, the On-call tab, w (In Progress and yours when nobody's, a worktree
# with an agent handed the issue's text and images), an existing worktree's space, a visual selection
# moved at once, folds, the help and its filter, projects, favorites, and Linear's two review
# views, kept to the pull requests Linear follows: their facts, Linear's review,
# what fails and what the bots found, w on one (a worktree with an agent, told to fix the
# review when there is something to fix, or the agent already on its branch), and a merge that offers to remove the
# worktree. Then: telling the agent you came from about an issue, handing one to the Hub agent
# and seeing its run on the row, a hub opened on the issue of the branch you are on and on the
# tab its opener asked for, and the context pane following its tab's branch.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
mod=$dotfiles/herdr-app/.config/herdr-app/mods/linear-hub
scratch=$(mktemp -d /tmp/herdr-app-linear-hub.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
// Every element call answers the same chainable nothing; state objects answer like the app's.
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, image = element, svg = element, v_flex = element, h_flex = element, Input = element, TextView = element, Scrollbar = element, v_virtual_list = element;
export const VirtualListScrollHandle = { new: () => ({ scroll_to_item() {} }) };
export const InputState = {
  new: () => {
    const on = {};
    let text = "";
    const fire = (event) => on[event]?.(null, globalThis.cx);
    return {
      on: (event, handler) => { on[event] = handler; },
      value: () => text,
      set_value: (next) => { if (next !== text) { text = next; fire("change"); } },
      focus: () => fire("focus"),
      blur: () => fire("blur"),
    };
  },
};
STUB

cat > "$scratch/herdr.mjs" <<'STUB'
import { execFile } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
const stub = globalThis.stub;
const ok = (stdout) => ({ code: 0, stdout, stderr: "" });
const no = { code: 1, stdout: "", stderr: "" };
export const appHome = () => process.env.SCRATCH;
export const checking = () => false;
export const window = () => null;
export const theme = () => new Proxy({}, { get: () => "#000000" });
export const props = () => ({ overlay: "hub", ...stub.props });
export const closeOverlay = (id) => { stub.closed.push(id); stub.order.push("close"); return null; };
export const openOverlay = (spec) => { stub.overlays.push(spec); stub.order.push("open"); return "overlay"; };
export const notify = (note) => { stub.toasts.push(note); };
export const run = (name, args) => { stub.ran.push([name, args]); };
export const focused = () => stub.focused;
export const spaces = () => stub.spaces;
export const panes = () => stub.panes;
export const agents = () => stub.agents;
export const nextCommand = () => new Promise((resolve) => stub.commands.push(resolve));
export async function exec(command, args = [], options = {}) {
  stub.busy++;
  try {
    return await answer(command, args, options);
  } finally {
    stub.busy--;
  }
}
function answer(command, args, options) {
  if (command === "security") return security(args);
  if (command === "sh" && args[1].startsWith("security -i")) return security(["-i", args[3]]);
  if (command === "gh") return github(args);
  if (command === "hc") return told(args);
  if (command === "git") return git(args, options);
  if (command === "test") return stub.reviewSkill ? ok("") : no;
  if (command === "curl") return download(args);
  return new Promise((resolve) => execFile(command, args, (error, stdout, stderr) => resolve({ code: error ? error.code ?? 1 : 0, stdout, stderr })));
}
function github(args) {
  if (args[0] === "pr") stub.merged.push(args[2]);
  return ok(JSON.stringify({ data: stub.gh }));
}
function told([, terminal, text]) {
  stub.sent.push([terminal, text]);
  return ok("");
}
function git(args, options) {
  if (args[0] === "worktree" && args[1] === "add" && stub.addFails) return { code: 128, stdout: "", stderr: "fatal: a worktree is already there" };
  if (args[0] === "worktree" && args[1] === "add") stub.added.push(args.slice(2));
  if (args[0] === "worktree") return ok(stub.checkouts);
  if (args.includes("--show-toplevel")) return ok(options.cwd);
  if (args.includes("--git-common-dir")) return ok(`${options.cwd}/.git`);
  if (args[0] === "config") return stub.origins[options.cwd] ? ok(`${stub.origins[options.cwd]}\n`) : no;
  if (args[0] === "fetch") stub.fetched.push(args[2]);
  return ok("");
}
function download(args) {
  writeFileSync(args[args.indexOf("-o") + 1], "an image");
  return ok("image/png");
}
function security(args) {
  if (args[0] === "-i") {
    const hex = / -X ([0-9a-f]+)/.exec(readFileSync(args[1], "utf8"))[1];
    stub.keychain = Buffer.from(hex, "hex").toString();
    return ok("");
  }
  if (args[0] === "delete-generic-password") stub.keychain = null;
  return stub.keychain ? ok(`${stub.keychain}\n`) : { code: 44, stdout: "", stderr: "" };
}
STUB

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => specifier in stubs ? { url: \`file://$scratch/\${stubs[specifier]}\`, shortCircuit: true } : next(specifier, context),
});
const fail = (message) => { console.error("FAIL:", message); process.exit(1); };
const same = (got, want, what) => { if (JSON.stringify(got) !== JSON.stringify(want)) fail(\`\${what}: got \${JSON.stringify(got)}, wanted \${JSON.stringify(want)}\`); };

// ── the world the hub runs in ──────────────────────────────────────────────
// Two spaces: the repo you are in, and a worktree on ENG-1's branch with an agent at work.
const stub = globalThis.stub = {
  keychain: null, busy: 0, props: {}, closed: [], order: [], added: [], overlays: [], toasts: [], ran: [], commands: [], fetched: [], gh: {}, checkouts: "", reviewSkill: true,
  origins: { "/repo": "git@github.com:o/r.git" },
  sent: [], merged: [],
  focused: { space: "s1", tab: "t1", cwd: "/repo", terminal: "a0", agent: "a0" },
  spaces: [{ id: "s1", machine: null, folder: "/repo", tabs: [{ id: "t1" }], active: true }, { id: "s2", machine: null, folder: "/repo-eng-1", tabs: [{ id: "t2" }] }],
  panes: [{ pane: "p2", tab: "t2", branch: "me/eng-1", cwd: "/repo-eng-1" }],
  agents: [{ address: "a1", pane: "p2", space: "s2", status: "working" }],
};
const store = new Map();
globalThis.localStorage = { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => { store.set(k, String(v)); } };
const opened = [], copied = [];
const cx = globalThis.cx = {
  notify() {}, stop_propagation() {},
  spawn: (work) => { work(cx); },
  timer: { every() {}, after: (_ms, work) => setTimeout(() => work(cx), 0) },
  focus_handle: () => ({ focus: () => hub?.prompt.input.blur() }),
  open_url: (url) => { opened.push(url); },
  write_to_clipboard: (text) => { copied.push(text); },
};
// Waits until nothing the hub started (a command, a request) is still running.
async function settle() {
  for (let quiet = 0; quiet < 3; quiet = stub.busy ? 0 : quiet + 1) await new Promise((r) => setTimeout(r, 5));
}
async function until(condition, what) {
  for (let i = 0; i < 400 && !condition(); i++) await new Promise((r) => setTimeout(r, 10));
  if (!condition()) fail(\`timed out waiting for \${what}\`);
}

// ── Linear, as the hub's requests see it ───────────────────────────────────
const { QUERIES } = await import("$mod/linear.js");
const now = new Date().toISOString();
const states = { todo: { id: "st-todo", name: "Todo", type: "unstarted", color: "#aaa", position: 1 }, doing: { id: "st-doing", name: "In Progress", type: "started", color: "#fc0", position: 2 }, done: { id: "st-done", name: "Done", type: "completed", color: "#0c0", position: 3 } };
const issue = (n, state, assignee) => ({ id: \`i\${n}\`, identifier: \`ENG-\${n}\`, title: \`Issue \${n}\`, url: \`https://linear.app/x/issue/ENG-\${n}\`, priority: n === 1 ? 1 : 0, priorityLabel: n === 1 ? "Urgent" : "No priority", branchName: \`me/eng-\${n}\`, updatedAt: now, state, assignee, team: { id: "team", key: "ENG" }, project: null });
const me = { id: "me", displayName: "Me", isMe: true };
const issues = { i1: issue(1, states.doing, me), i2: issue(2, states.todo, null), i3: issue(3, states.todo, { id: "ann", displayName: "Ann", isMe: false }) };
const descriptions = { i1: "First.\\n\\n\`\`\`\\ncode\\n\\nstill code\\n\`\`\`\\n\\nLast.", i2: "Look:\\n\\n![shot](https://uploads.linear.app/x/shot)", i3: "" };
const project = (n, name) => ({ id: \`p\${n}\`, name, url: \`https://linear.app/x/project/p\${n}\`, progress: 0.5, targetDate: null, priority: 2, priorityLabel: "High", status: { name: "In Progress", type: "started", color: "#fc0", position: 1 }, lead: { displayName: "Ann" } });
const updates = [], comments = [], tokenPosts = [], bearers = [];
const change = (id, input) => {
  if (input.stateId) issues[id] = { ...issues[id], state: Object.values(states).find((s) => s.id === input.stateId) };
  if (input.assigneeId) issues[id] = { ...issues[id], assignee: me };
  return issues[id];
};
const answers = {
  myIssues: () => ({ viewer: { assignedIssues: { nodes: [issues.i2, issues.i1] } } }),
  issue: ({ id }) => ({ issue: { ...issues[id], description: descriptions[id], labels: { nodes: [] }, attachments: { nodes: [{ title: "#7 fix", url: "https://github.com/o/r/pull/7", sourceType: "github" }] }, comments: { nodes: [{ id: "c1", body: "A comment.", createdAt: now, user: { displayName: "Ann" } }] } } }),
  findIssues: ({ filter }) => ({ issues: { nodes: filter.searchableContent ? [issues.i3, issues.i1] : filter.number.eq === 3 ? [issues.i3] : [] } }),
  savedViews: () => ({ customViews: { nodes: [
    { id: "v2", name: "My projects", facet: { sortOrder: 2, sourcePage: "projects", sourceTeam: null } },
    { id: "v1", name: "Roadmap", facet: { sortOrder: 1, sourcePage: "projects", sourceTeam: null } },
    { id: "v4", name: "Roadmap", facet: { sortOrder: 0, sourcePage: "projects", sourceTeam: { key: "ADM" } } },
    { id: "v3", name: "On-call", facet: { sortOrder: 0, sourcePage: "teamIssues", sourceTeam: { key: "ENG" } } },
    { id: "v5", name: "Other Issues", facet: { sortOrder: 1, sourcePage: "teamIssues", sourceTeam: { key: "ENG" } } },
  ] } }),
  projects: () => ({ projects: { nodes: [project(1, "Everything")] } }),
  project: ({ id }) => ({ project: { ...project(Number(id.slice(1)), "as read"), description: "Short.", content: "Long.\\n\\nMore." } }),
  viewProjects: ({ id }) => ({ customView: { projects: { nodes: [project(2, \`In \${id}\`)] } } }),
  projectIssues: () => ({ project: { issues: { nodes: [issues.i3] } } }),
  viewIssues: ({ id }) => ({ customView: { issues: { nodes: id === "v3" ? [issues.i3, issues.i1] : [issues.i3] } } }),
  favorites: () => ({ favorites: { nodes: [
    { id: "f-folder", type: "folder", title: "Team", detail: null, url: null, sortOrder: 1, folderName: "Team", parent: null, issue: null, project: null, customView: null },
    { id: "f-view", type: "customView", title: "Bugs", detail: null, url: "/x/view/bugs", sortOrder: 1, folderName: null, parent: { id: "f-folder" }, issue: null, project: null, customView: { id: "v9", name: "Bugs", modelName: "Issue" } },
    { id: "f-cycle", type: "cycle", title: "Cycle 4", detail: "Engineering", url: "/x/cycle/4", sortOrder: 9, folderName: null, parent: null, issue: null, project: null, customView: null },
    { id: "f-issue", type: "issue", title: "ENG-1", detail: null, url: issues.i1.url, sortOrder: 2, folderName: null, parent: null, issue: issues.i1, project: null, customView: null },
  ] } }),
  appUsers: () => ({ users: { nodes: [{ id: "bot", displayName: "pickitoobot", active: true }] } }),
  agentRuns: () => ({ agentSessions: { nodes: [{ status: "awaitingInput", updatedAt: now, issue: { id: "i2" }, appUser: { displayName: "pickitoobot" } }] } }),
  issueOnBranch: ({ branch }) => ({ issueVcsBranchSearch: branch === "me/eng-1" ? { id: "i1" } : null }),
  teamStates: () => ({ team: { states: { nodes: [states.done, states.todo, states.doing] } } }),
  viewer: () => ({ viewer: { id: "me" } }),
  updateIssue: ({ id, input }) => { updates.push({ id, input }); return { issueUpdate: { issue: change(id, input) } }; },
  updateIssues: ({ ids, input }) => { updates.push({ ids, input }); return { issueBatchUpdate: { issues: ids.map((id) => change(id, input)) } }; },
  comment: ({ input }) => { comments.push(input); return { commentCreate: { success: true } }; },
};
globalThis.fetch = async (url, options = {}) => {
  stub.busy++;
  try {
    if (url.includes("/cancel")) throw new Error("connection refused");
    if (url.endsWith("/oauth/revoke")) return { ok: true, status: 200 };
    if (url.endsWith("/oauth/token")) {
      tokenPosts.push(Object.fromEntries(new URLSearchParams(options.body)));
      const n = tokenPosts.length;
      return { ok: true, status: 200, json: async () => ({ access_token: \`access-\${n}\`, refresh_token: \`refresh-\${n}\`, expires_in: n === 1 ? 60 : 86400 }) };
    }
    const { query, variables } = JSON.parse(options.body);
    bearers.push(options.headers.Authorization);
    const name = Object.keys(QUERIES).find((k) => QUERIES[k] === query);
    return { ok: true, status: 200, json: async () => ({ data: answers[name](variables) }) };
  } finally {
    stub.busy--;
  }
};

// ── GitHub, as gh's GraphQL answers ────────────────────────────────────────
const botThread = (replies) => ({ isResolved: false, path: "src/a.ts", comments: { totalCount: 1 + replies, nodes: [{ author: { __typename: "Bot" }, body: '<img src="badge"> **Off by one.**\\n\\nThe loop skips the last row.' }] } });
const checks = (state, ...runs) => ({ nodes: [{ commit: { statusCheckRollup: { state, contexts: { nodes: runs.map(([name, conclusion]) => ({ __typename: "CheckRun", name, conclusion })) } } } }] });
const pr = (n, more = {}) => ({ number: n, title: \`pr \${n}\`, url: \`https://github.com/o/r/pull/\${n}\`, state: "OPEN", isDraft: false, createdAt: now, updatedAt: now, reviewDecision: null, additions: 10, deletions: 2, body: "What it does.", headRefName: \`b\${n}\`, baseRefName: "main", author: { login: "ann" }, reviewRequests: { nodes: [] }, latestReviews: { nodes: [] }, repository: { name: "r", nameWithOwner: "o/r" }, comments: { nodes: [{ body: \`https://linear.app/x/review/pr-\${n}\` }] }, reviewThreads: { nodes: [] }, commits: checks("SUCCESS", ["build", "SUCCESS"]), ...more });
// A pull request as the past groups are asked for it: no checks, no threads.
const past = (n, state) => { const { reviewDecision, reviewThreads, commits, reviewRequests, latestReviews, ...brief } = pr(n, { state }); return brief; };
const red = pr(1, { comments: { nodes: [{ body: "Review in Linear: https://linear.app/x/review/pr-1-abc" }] }, reviewThreads: { nodes: [botThread(0), botThread(1)] }, commits: checks("FAILURE", ["build", "SUCCESS"], ["e2e", "FAILURE"]), reviewRequests: { nodes: [{ requestedReviewer: { login: "me" } }, { requestedReviewer: null }] }, latestReviews: { nodes: [{ state: "COMMENTED", author: { login: "me" } }, { state: "CHANGES_REQUESTED", author: { login: "bob" } }, { state: "APPROVED", author: null }] } });
const approved = pr(2, { reviewDecision: "APPROVED" });
const mine = pr(3, { title: "fix: the thing ENG-1" });
// One that Linear doesn't follow: it left no link on it.
const elsewhere = pr(4, { comments: { nodes: [] } });
stub.gh = { needs: { nodes: [red] }, reviewing: { nodes: [red, approved] }, done: { nodes: [past(5, "MERGED")] }, open: { nodes: [mine, elsewhere] }, merged: { nodes: [past(6, "MERGED")] }, closed: { nodes: [] } };

// ── the hub ────────────────────────────────────────────────────────────────
const auth = await import("$mod/auth.js");
const { TABS } = await import("$mod/sources.js");
const { HELP, filterHelp } = await import("$mod/keys.js");
const { Hub } = await import("$mod/hub.js");
const { ContextPane } = await import("$mod/pane.js");
let hub = new Hub();
hub.init(cx);
const press = async (...keys) => { for (const key of keys) hub.press(key, cx); await settle(); hub.render(); };
const command = async (name) => { stub.commands.shift()(name); await settle(); hub.render(); };
// Types into the bottom line the way the app's input does, then Enter.
const enter = async (text) => { await settle(); hub.prompt.input.set_value(text); hub.prompt.enter(cx); await settle(); hub.render(); };
const model = () => hub.model;
const keys = () => model().shown().map((row) => row.key);
// What the app would report after laying the document out: the pane's height and each block's.
const measure = (pane, block) => { hub.scroller.measurePane(pane, cx); hub.document().blocks.forEach((_b, i) => hub.scroller.measureBlock(i, block, cx)); };
const chips = (tab) => model().chips(TABS[tab]).map((v) => v.name);
// The keys on the bottom line: the first with what it does, and all of them.
const firstHint = () => hub.hints()[0].join(" ");
const hintKeys = () => hub.hints().map((hint) => hint[0]).join(" ");
// Whether each of these is among the hints, as "key what it does".
const hinted = (...hints) => hints.map((hint) => hub.hints().some((shown) => shown.join(" ") === hint));
await settle();
hub.render();

// Signed out: My issues asks for the sign-in, and Reviews having loaded doesn't hide that.
if (!model().needsSignIn()) fail("signed out, My issues doesn't ask for the sign-in");
same(firstHint(), "Enter sign in", "signed out, the hints say how to sign in");
await press("l");
if (model().needsSignIn()) fail("Reviews asks for a Linear sign-in");
const groups = () => model().shown().map((r) => \`\${r.group}:\${r.key}\`);
same([chips(1), groups(), model().tabCounts()[1]], [["To review", "Created"], ["Needs your review:#1", "You're reviewing:#2", "Done:"], "1"], "Linear's To review: each pull request once, Done folded, the tab counting what waits");
await press("L");
same(groups(), ["Open:#3", "Merged:"], "Linear's Created, without the pull request Linear doesn't follow");
same(hintKeys(), "Enter o w M a J / K / ?", "on a pull request, the hints are its keys");
await press("j", "z", "o");
same([groups(), model().chosen().detail], [["Open:#3", "Merged:#6"], "+10 -2 · now"], "a past group opens: its heading says merged, and one repository goes unsaid");
same(hinted("o GitHub", "w work on it", "M merge"), [true, false, false], "a merged pull request is hinted no work or merge");
await press("z", "c", "H");
await press("h");
if (!model().needsSignIn()) fail("back on My issues, the sign-in is no longer asked for");

// Enter signs in: the browser "approves" by calling the listener with the authorize URL's state.
hub.press("enter", cx);
await until(() => opened.length === 1, "the authorize page");
const authorize = new URL(opened[0]);
same([authorize.searchParams.get("code_challenge_method"), authorize.searchParams.get("client_id")], ["S256", auth.CLIENT_ID], "authorize URL");
const challenge = execFileSync("python3", ["-c", "import base64,hashlib,sys; print(base64.urlsafe_b64encode(hashlib.sha256(sys.argv[1].encode()).digest()).decode().rstrip('='))", auth.makePkce("a-verifier").verifier]).toString().trim();
same(auth.makePkce("a-verifier").challenge, challenge, "PKCE challenge");
await new Promise((r) => setTimeout(r, 1000));
const page = execFileSync("curl", ["-fsS", \`http://127.0.0.1:\${auth.CALLBACK_PORT}/callback?code=the-code&state=\${authorize.searchParams.get("state")}\`]).toString();
if (!page.includes("connected")) fail(\`callback page: \${page}\`);
await until(() => !hub.connecting, "the sign-in to finish");
await settle();
hub.render();
same([tokenPosts[0].grant_type, tokenPosts[0].code, Boolean(tokenPosts[0].code_verifier)], ["authorization_code", "the-code", true], "code exchange");
// The first token expires within the margin: the lists that load next refresh it, once.
same(tokenPosts.slice(1).map((p) => [p.grant_type, p.refresh_token]), [["refresh_token", "refresh-1"]], "refresh");
same([...new Set(bearers)], ["Bearer access-2"], "tokens sent to Linear");
same(JSON.parse(stub.keychain).access_token, "access-2", "keychain");
if (model().needsSignIn()) fail("signed in, the sign-in is still asked for");

// Issues: yours, work under way first; a team's pinned views as chips, L and H step them.
same([chips(0), keys()], [["My issues", "Other Issues"], ["ENG-1", "ENG-2"]], "my issues");
await press("L");
same([model().view(TABS[0]).name, keys()], ["Other Issues", ["ENG-3"]], "a team's saved view");
await press("H");
same(keys(), ["ENG-1", "ENG-2"], "back on My issues");

// A digit is a tab, not a count: nothing waits to be typed, and the tab keeps its view.
await press("2");
same([model().tab, hub.pending()], [1, ""], "2 is Reviews");
await press("1");
same([model().tab, keys()], [0, ["ENG-1", "ENG-2"]], "1 is back on Issues");
await press("j");
same(model().chosen().key, "ENG-2", "j");
await press("g", "g");
same(model().chosen().key, "ENG-1", "gg");
await press("G");
same(model().chosen().key, "ENG-2", "G");
await press("g", "g");
same(model().chosen().key, "ENG-1", "gg");
same(model().chosen().detail, "now", "an urgent issue's priority is its icon, not a word in the detail");

// What is under way for ENG-1 in herdr: an agent on its branch, and the pull request naming it.
same(hub.marksOf(model().chosen(), hub.world()), [{ text: "agent working", tone: "working" }, { text: "#3", tone: "done" }], "in flight");
same(hub.marksOf(model().shown()[1], hub.world()), [{ text: "pickitoobot needs you", tone: "blocked" }], "the Hub agent's run on the server");
same(hinted("gp pull request", "w go to its agent", "w work on it", "d delegate"), [true, true, false, false], "an issue with an agent and a pull request: go to them, nothing to start");
await press("j");
same(hinted("gp pull request", "w go to its agent", "w work on it", "d delegate"), [false, false, true, false], "an issue not begun, handed to the Hub agent: work on it");
await press("k");
stub.gh.onBranch = { nodes: [mine] };
await press("g", "p");
same([model().source().title, keys(), hub.document().title], ["ENG-1's pull request", ["#3"], "fix: the thing ENG-1"], "gp: the issue's pull request, read in the hub");
await press("enter");
same(opened.at(-1), "https://linear.app/x/review/pr-3", "Enter there is Linear's review of it");
await press("o");
same(opened.at(-1), "https://github.com/o/r/pull/3", "o there is GitHub");
await press("h");
same(model().chosen().key, "ENG-1", "h is back on the issue");
await press("o");
same(opened.at(-1), "https://linear.app/x/issue/ENG-1", "o on an issue opens it in Linear");
await press("w");
same([stub.ran.at(-1), stub.closed], [["agent.focus", { terminal: "a1" }], ["hub"]], "w on an issue with an agent goes to it");

// The preview: the chosen issue's description and comments, read once the cursor rests; J
// scrolls it half a page from the list, p hides it.
same([hub.document().loading, hub.document().blocks.length, hub.document().tags[0].text], [false, 5, "agent working"], "preview");
same(hub.document().facts.find((f) => f.text === "Urgent").priority, 1, "the priority fact carries its priority, drawn as Linear's icon");
same(hub.document().facts[1].status.type, "started", "the state fact carries its status, drawn as Linear's icon");
await press("J");
same(hub.scroller.top, 0, "a document not measured to overflow doesn't scroll");
measure(100, 40);
same(hub.scroller.last(hub.blockCount()), 3, "five blocks of 40 in a pane of 100: more below");
await press("J");
same(hub.scroller.top, 1, "J scrolls half a pane");
await press("j");
same([hub.scroller.top, hub.document().blocks[0], /uploads\/[0-9a-f]{16}\.png\$/.test(hub.document().blocks[1].image)], [0, { markdown: "Look:" }, true], "the next row's document: from the top, its image a saved file");
await press("k");
await press("p");
same([model().preview, store.get("preview")], [false, "off"], "p");
await press("p");

// The filter: / takes the keyboard, smartcase, Enter keeps it, n steps round, Esc clears it.
await press("/");
same(hub.modeLabel(), "SEARCH", "/");
same(firstHint(), "Enter keep", "the filter's hints");
hub.prompt.input.set_value("eng-1");
same(keys(), ["ENG-1"], "filter ignoring case");
hub.prompt.input.set_value("Eng-1");
same(keys(), [], "filter with a capital");
await enter("issue");
same([hub.mode(), keys(), hub.sign()], ["list", ["ENG-1", "ENG-2"], "/"], "Enter keeps the filter");
same(hinted("n / N next / previous match", "Esc clear the filter"), [true, true], "a kept filter is hinted how to step through and clear");
await press("n", "n");
same(model().chosen().key, "ENG-1", "n comes round");
await command("escape");
same([model().filter, stub.closed.length], ["", 1], "Esc clears the filter first");
await press("n");
same(hub.note.failed, true, "n without a filter");

// A filter nothing here matches goes to the whole workspace; several finds are listed.
await press("/");
await enter("zzz");
same([model().source().title, keys(), model().filter], ['"zzz" in Linear', ["ENG-1", "ENG-3"], ""], "workspace lookup");
await press("h");

// : finds an issue by its key: it is listed, chosen and previewed.
await press(":");
same(hub.modeLabel(), "COMMAND", ":");
await enter("ENG-3");
same([model().source().title, keys(), hub.document().title], ['"ENG-3" in Linear', ["ENG-3"], "Issue 3"], ":ENG-3");
await press("h");

// Enter reads the issue: the moves now scroll its document (description in blocks with the
// fence whole, then its comments), and h gives them back to the list. m writes a comment.
await press("g", "g", "enter");
measure(100, 40);
same([hub.mode(), hub.modeLabel(), hub.scroller.top], ["reading", "READ", 0], "Enter on an issue");
same(firstHint(), "j / k scroll", "the hints while reading");
await press("j");
same([hub.scroller.top, model().chosen().key], [1, "ENG-1"], "j while reading");
await press("G");
same([hub.scroller.top, hub.documentScroll().from], [3, 3], "G while reading: as far as it scrolls");
measure(1000, 40);
same([hub.documentScroll().from, hub.scroller.last(hub.blockCount())], [0, 0], "a pane it fits in shows it whole");
await press("m");
same(hub.modeLabel(), "COMMENT", "m");
await enter("Looks good.");
same(comments, [{ issueId: "i1", body: "Looks good." }], "comment");
await press("b", "h");
same([copied.at(-1), hub.mode()], ["me/eng-1", "list"], "keys while reading");
same(firstHint(), "Enter read", "on an issue, the hints are its keys");

// Status menu: the team's states in Linear's order, the current one chosen; a digit picks.
await press("c");
same([hub.mode(), hub.menu.items.map((i) => i.label), hub.menu.at], ["menu", ["Todo", "In Progress", "Done"], 1], "status menu");
same(hub.menu.items.map((i) => i.status.type), ["unstarted", "started", "completed"], "each status carries its type, drawn as Linear's icon");
same(firstHint(), "j / k move", "the menu's hints");
hub.press("3", cx);
same([updates.length, keys(), model().chosen().key], [0, ["ENG-2", "ENG-1"], "ENG-2"], "a move shows before Linear answers, the next row under the cursor");
await settle();
same([updates.at(-1), keys()], [{ ids: ["i1"], input: { stateId: "st-done" } }, ["ENG-2", "ENG-1"]], "status change");

// . moves the row now under the cursor to that status too, and u puts it back.
await press(".");
same([updates.at(-1), keys()], [{ ids: ["i2"], input: { stateId: "st-done" } }, ["ENG-2", "ENG-1"]], ".");
await press("u");
same([updates.at(-1), model().shown().map((r) => r.group)], [{ ids: ["i2"], input: { stateId: "st-todo" } }, ["Todo", "Done"]], "u");
await press("u");
same([hub.note.failed, updates.length], [true, 3], "u with nothing left to undo");

// w on an issue not started and nobody's: In Progress and yours, then a worktree made the
// git-worktree mod's way, no dialog, and its space with an agent pointed at the issue's text and
// its images, saved as files.
await press("g", "g");
hub.press("w", cx);
const cursorAtW = model().cursor();
hub.press("j", cx);
same([hub.mode(), hub.work.steps.map((step) => step.text), model().cursor(), hub.press("escape", cx)], ["working", ["In Progress and yours in Linear", "Making its worktree, with an agent in it"], cursorAtW, true], "w shows its steps instead of the list, and keys (Esc too) wait");
await settle();
hub.render();
const context = \`\${process.env.SCRATCH}/linear-hub/context/ENG-2.md\`;
same(updates.at(-1), { id: "i2", input: { stateId: "st-doing", assigneeId: "me" } }, "start in Linear");
same([stub.added.at(-1), stub.ran.at(-1)], [["/repo-eng-2", "me/eng-2"], ["space.new", { folder: "/repo-eng-2", machine: "", tab: "ENG-2", argv: ["claude", \`Work on the Linear issue ENG-2: https://linear.app/x/issue/ENG-2\\nIts description and comments are saved in \${context}, which names its images as files.\`] }]], "the worktree made, and its space opened with the agent");
const saved = readFileSync(context, "utf8");
const image = /!\\[shot\\]\\((.*\\/linear-hub\\/uploads\\/[0-9a-f]{16}\\.png)\\)/.exec(saved)?.[1];
if (!saved.includes("# ENG-2: Issue 2") || !image || !saved.includes("A comment.")) fail(\`saved context: \${saved}\`);
same(readFileSync(image, "utf8"), "an image", "saved image");
same([stub.closed.length, stub.overlays.length], [2, 0], "the hub closes once the space is open; no dialog on the way");

// A branch that already has a checkout: its space is gone to, and no second worktree is made.
stub.checkouts = "worktree /repo\\nHEAD 1\\nbranch refs/heads/main\\n\\nworktree /repo-eng-2\\nHEAD 2\\nbranch refs/heads/me/eng-2\\n";
stub.spaces.push({ id: "s3", machine: null, folder: "/repo-eng-2", tabs: [{ id: "t3" }] });
await press("w");
same([stub.ran.at(-1), stub.added.length], [["space.select", { id: "s3" }], 1], "existing worktree: its space, no second worktree made");
stub.checkouts = "";

// V selects rows; c then moves them all in one request, and y copies their keys.
await press("r");
await press("g", "g", "V", "j");
same([hub.mode(), hub.pending()], ["visual", "2 selected"], "V");
same(firstHint(), "j / k extend", "the hints over a selection");
same(hinted("a ask my agent", "a new agent", "A tell the agent"), [true, false, false], "over a selection, a asks your agent; no A");
await press("c");
same(hub.menu.title, "Move 2 issues to", "status menu for a selection");
await press("1");
same([updates.at(-1), hub.mode(), keys()], [{ ids: ["i2", "i1"], input: { stateId: "st-todo" } }, "list", ["ENG-2", "ENG-1"]], "moved together");
await press("g", "g", "V", "j", "y");
same([copied.at(-1), hub.mode()], ["ENG-2\\nENG-1", "list"], "y on a selection");

// w over a selection: a worktree and an agent for each issue, but ENG-1 is left to the agent
// already at it; W: one worktree, on the first issue's branch, one agent told about them all.
const madeBefore = stub.added.length;
await press("g", "g", "V", "j", "w");
same([stub.added.slice(madeBefore), stub.ran.at(-1)[1].tab, stub.closed.length], [[["/repo-eng-2", "me/eng-2"]], "ENG-2", 4], "w on a selection: a worktree each, none where an agent is at it, then the hub closes");
await press("g", "g", "V", "j", "W");
same(stub.added.slice(madeBefore + 1), [["/repo-eng-2", "me/eng-2"]], "W on a selection: one worktree, on the first issue's branch");
const together = stub.ran.at(-1)[1].argv[1];
if (!together.startsWith("Work on these Linear issues together") || !together.includes("ENG-2: Issue 2") || !together.includes("ENG-1: Issue 1")) fail(\`W's agent: \${together}\`);

// Folds: zc shrinks the group to one row the cursor lands on, Enter or zo opens it again.
await press("z", "c");
same([model().shown().map((r) => \`\${r.kind}:\${r.title}:\${r.detail}\`), model().chosen().kind, JSON.parse(store.get("folds")).mine], [["fold:Todo:2 folded"], "fold", ["Todo"]], "zc");
await press("enter");
same([keys(), model().chosen().key], [["ENG-2", "ENG-1"], "ENG-2"], "Enter on a fold");
await press("z", "M");
same(model().shown().length, 1, "zM");
await press("z", "R");
same(keys(), ["ENG-2", "ENG-1"], "zR");

// On-call: a tab to itself for the saved view of that name, which the Issues chips then leave out.
await press("3");
same([TABS[model().tab].label, model().source().title, keys()], ["On-call", "On-call", ["ENG-3", "ENG-1"]], "on-call tab");

// Projects: the workspace's pinned views as chips in Linear's order (a team's own left out),
// 4gt goes to the tab, L steps the chips, Enter drills in.
await press("4");
same([chips(3), keys().length, model().shown()[0].title], [["All projects", "Roadmap", "My projects"], 1, "Everything"], "projects");
same([hub.document().loading, hub.document().facts.map((f) => [f.text, f.priority ?? ""]), hub.document().blocks.map((b) => b.markdown)], [false, [["In Progress", ""], ["High", 2], ["50% done", ""], ["led by Ann", ""]], ["Short.", "Long.", "More."]], "a project's preview");
await press("L");
same([model().view(TABS[3]).name, model().shown()[0].title], ["Roadmap", "In v1"], "saved view");
await press("enter");
same([model().drilled.length, keys(), model().shown()[0].detail.startsWith("Ann")], [1, ["ENG-3"], true], "project's issues");
const updatesBefore = updates.length;
await press("w");
same([updates.length, stub.ran.at(-1)[1].tab], [updatesBefore, "ENG-3"], "w on someone else's issue: its worktree, Linear left as it is");
stub.addFails = true;
await press("w");
same([hub.mode(), hub.note], ["list", { text: "fatal: a worktree is already there", failed: true }], "a worktree git won't make: back to the list, saying why");
stub.addFails = false;
await press("h");
same([model().drilled.length, model().shown()[0].title], [0, "In v1"], "h goes back out");

// Favorites: loose ones in sidebar order, then each folder's; a view drills into its issues.
await press("l");
same(model().shown().map((r) => \`\${r.group}:\${r.kind}:\${r.title}\`), ["Favorites:issue:Issue 1", "Favorites:link:Cycle 4", "Team:issueView:Bugs"], "favorites");
same(model().shown()[1].url, "https://linear.app/x/cycle/4", "favorite URL");
await press("j");
same([hub.document().title, hub.document().facts, hub.document().empty], ["Cycle 4", [{ text: "Engineering" }], ""], "a link's preview");
await press("G", "enter");
same(keys(), ["ENG-3"], "favorite view's issues");

// The help: / filters its keys, Esc clears the filter, then closes it.
const closedBefore = stub.closed.length;
await press("?", "/");
hub.prompt.input.set_value("fold");
same([hub.mode(), hub.help, filterHelp(HELP, hub.helpFilter).map(([title]) => title)], ["prompt", true, ["Fold and select"]], "help filter");
await command("escape");
same([hub.mode(), hub.helpFilter], ["help", ""], "Esc clears the help's filter");
await command("escape");
same([hub.help, stub.closed.length], [false, closedBefore], "Esc closes the help, not the hub");

// Reviews: what stands out about each pull request; Enter opens Linear's review of it, o the
// pull request itself.
await press("2");
same([model().shown()[0].detail, model().shown()[0].tone, model().shown()[1].detail, model().shown()[1].tone], ["checks failing · 1 open comment · +10 -2 · now", "blocked", "approved · +10 -2 · now", "done"], "pull request facts");
const { pullRequestTone } = await import("$mod/rows.js");
const toneWith = (facts) => pullRequestTone({ state: "open", draft: false, checks: null, decision: null, ...facts });
const { groupRows, pullRequest } = await import("$mod/reviews.js");
const { documentOf } = await import("$mod/documents.js");
const inRepo = (repo) => ({ url: repo, repo, state: "merged", draft: false, checks: null, decision: null, botFindings: [], additions: 1, deletions: 1, updatedAt: now });
same(groupRows({ groups: [{ name: "Merged" }, { name: "Done" }] }, [[inRepo("js")], [inRepo("infra")]]).map((row) => row.detail), ["+1 -1 · js · now", "merged · +1 -1 · infra · now"], "two repositories are told apart, and a group not named for the state says it");
same(groupRows({ groups: [{ name: "Merged" }, { name: "Done" }] }, [[inRepo("js")], [{ ...inRepo("infra"), state: "open", draft: true }]]).map((row) => row.icon), ["linear-hub/icons/pr-merged", "linear-hub/icons/pr-draft"], "a pull request row leads with its state's icon, as Linear's");
same([toneWith({}), toneWith({ draft: true }), toneWith({ checks: "running" }), toneWith({ state: "merged" }), toneWith({ state: "closed" })], ["done", null, "ansi3", "ansi4", null], "ready is green, running yellow, merged blue, a draft or a closed one grey");
same(hub.document().facts.map((f) => [f.text, f.tone ?? "", f.icon ?? ""]), [["#1", "", ""], ["Open", "done", "linear-hub/icons/pr-open"], ["ann", "foreground", ""], ["now", "", ""], ["+10", "done", ""], ["−2", "blocked", ""], ["main ← b1", "", ""]], "its state as Linear's icon, who opened it, when, its size and which branch into which, above the title");
same(hub.document().properties.map((row) => [row.label, row.values.map((v) => [v.text, v.tone, v.icon ?? ""])]), [["Review", [["bob", "blocked", "reviewer/changes"], ["ghost", "done", "linear/icons/check"], ["me", "ansi3", "linear/icons/idle"]]], ["Checks", [["e2e failing", "blocked", "linear/icons/cross"], ["1 open comment", "ansi3", ""]]]], "under the title, two rows: reviewers worst first, each with its icon, then what fails and the comments nobody answered");
same(groupRows({ groups: [{ name: "Open" }] }, [[pullRequest(pr(7))]]).map((row) => documentOf(row, {}, []).properties.map((p) => [p.label, p.values.map((v) => v.text)]))[0], [["Checks", ["1 passed"]]], "passing checks are counted, and a row with nothing to say is left out");
same(hub.document().blocks.slice(0, 4).map((b) => b.markdown), ["What it does.", "**Comment** · \`src/a.ts\`", "**Off by one.**", "The loop skips the last row."], "the description, then the bot's comment nobody answered");
await press("enter");
same(opened.at(-1), "https://linear.app/x/review/pr-1-abc", "Linear's review");
await press("j", "enter");
same(opened.at(-1), "https://linear.app/x/review/pr-2", "the next one's review");
await press("o");
same(opened.at(-1), "https://github.com/o/r/pull/2", "o on a pull request");

// w on a pull request with nothing to fix: the branch fetched into the open space's repo, a
// worktree on it, and an agent to talk it over with.
await press("w");
same([stub.fetched.at(-1), stub.ran.at(-1)[1]], ["b2:b2", { folder: "/repo-b2", machine: "", tab: "#2", argv: ["claude", "I want to talk this over. Read it, then wait for what I ask: change nothing and review nothing yet.\\n\\nPull request #2: pr 2\\nhttps://github.com/o/r/pull/2\\nLinear's review of it: https://linear.app/x/review/pr-2"] }], "w on a pull request: a worktree with an agent to talk to, no review run");

// w from a space on another machine makes the worktree there, though a space here is first.
const before = stub.focused;
stub.spaces.push({ id: "lab/s3", machine: "lab", folder: "/lab/repo", tabs: [{ id: "t3" }] });
stub.origins["/lab/repo"] = "https://github.com/o/r";
stub.focused = { space: "lab/s3", tab: "t3", cwd: "/lab/repo", terminal: "lab/t3" };
await press("w");
same([stub.ran.at(-1)[1].folder, stub.ran.at(-1)[1].machine], ["/lab/repo-b2", "lab"], "w from another machine's space: its worktree is made there");
stub.focused = before;
stub.spaces.pop();

// w on a branch already checked out here opens that checkout on this computer, whichever
// space has focus: a null machine would mean the focused space's.
stub.checkouts = "worktree /repo-b2\\nbranch refs/heads/b2\\n";
await press("w");
same(stub.ran.at(-1).slice(0, 1).concat(stub.ran.at(-1)[1].folder, stub.ran.at(-1)[1].machine), ["space.new", "/repo-b2", ""], "w on a checked-out branch: its space on this computer");
stub.checkouts = "";

// w with an agent on the pull request's branch goes to that agent.
stub.panes.push({ pane: "p9", tab: "t1", branch: "b2", cwd: "/repo" });
stub.agents.push({ address: "a9", pane: "p9", space: "s1", status: "idle" });
await press("w");
same(stub.ran.at(-1), ["agent.focus", { terminal: "a9" }], "w with an agent on the branch");

// M asks first; Enter squashes and merges, then offers to remove the worktree on that branch.
await press("M");
same([hub.mode(), hub.menu.title, stub.merged], ["menu", "Squash and merge #2: pr 2?", []], "M asks first");
await press("enter");
same([stub.merged, stub.overlays.at(-1).props], [["https://github.com/o/r/pull/2"], { space: "s1", action: "remove" }], "merge, then the worktree's removal offered");
same(stub.order.slice(-2), ["close", "open"], "the hub closes before the removal dialog opens");

// w on a pull request with the bots' findings: a new agent in a worktree on it, told to fix them.
await press("k", "w");
const fix = stub.ran.at(-1)[1];
same([stub.fetched.at(-1), fix.folder, fix.argv[0], fix.argv[1].includes("- src/a.ts: **Off by one.**")], ["b1:b1", "/repo-b1", "claude", true], "w with a review to fix");

// a tells the agent you came from: your words, then the issue and where its text is saved.
await press("1", "g", "g", "a");
same(hub.modeLabel(), "TO AGENT", "a");
await enter("fix it");
const [to, said] = stub.sent.at(-1);
same([to, said.split("\n").slice(0, 4)], ["a0", ["fix it", "", \`Linear issue \${model().chosen().key}: \${model().chosen().title}\`, model().chosen().url]], "told the agent");
if (!/saved in .*\/linear-hub\/context\/ENG-\d\.md/.test(said)) fail(\`no saved context in: \${said}\`);

// d asks, then hands the issue to the Hub agent.
await press("d");
same(hub.menu.title.includes("pickitoobot"), true, "d asks first");
await press("enter");
same(updates.at(-1), { ids: [model().chosen().issue.id], input: { delegateId: "bot" } }, "delegated");

// A new hub opens with the lists the last one had, before anything loads.
hub = new Hub();
hub.init(cx);
same([model().tab, keys()], [0, ["ENG-2", "ENG-1"]], "cached lists");
await settle();

// Opened from a terminal on an issue's branch, the hub starts on that issue; an opener's tab wins.
stub.focused = { space: "s2", pane: "p2", cwd: "/repo-eng-1" };
hub = new Hub();
hub.init(cx);
same([TABS[model().tab].label, model().chosen().key], ["Issues", "ENG-1"], "opens on your branch's issue");
stub.props = { tab: "reviews" };
hub = new Hub();
hub.init(cx);
same(TABS[model().tab].label, "Reviews", "opens on the tab asked for");
stub.props = {};
await settle();

// The context pane: its tab's branch's issue with that branch's pull request on top, followed
// when the branch changes; q closes this pane and no other.
stub.panes.push({ pane: "pm", tab: "t2", mod: "linear-hub" });
stub.focused = { space: "s2", tab: "t2", pane: "pm" };
stub.gh.onBranch = { nodes: [red] };
const pane = new ContextPane();
pane.init(cx);
pane.render(cx);
await settle();
same([pane.branch, pane.document().title, pane.document().blocks.slice(0, 2).map((b) => b.markdown)], ["me/eng-1", "Issue 1", ["**Pull request #1** · open · checks failing · 1 open comment · +10 -2", "**Failing checks**\\n- e2e"]], "context pane");
stub.panes.find((p) => p.pane === "p2").branch = "elsewhere";
pane.render(cx);
await settle();
same([pane.document(), pane.reason()], [null, "No Linear issue belongs to elsewhere."], "the pane follows its tab's branch");
pane.keyDown({ keystroke: "q", key_char: "q", modifiers: { control: false, platform: false, alt: false, shift: false } }, cx);
same(stub.ran.at(-1), ["pane.close", { pane: "pm" }], "q closes its own pane");
stub.panes.find((p) => p.pane === "p2").branch = "me/eng-1";

// :signout ends the grant and forgets the tokens.
await press("1", ":");
await enter("signout");
same([stub.keychain, model().needsSignIn()], [null, true], ":signout");

console.log("PASS herdr-app linear hub");
process.exit(0);
TEST

SCRATCH=$scratch node "$scratch/test.mjs"
