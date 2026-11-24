// What is already under way for an issue: the herdr space on its branch, the agent working
// there, its open pull request, and the Hub agent's run on the server. Pure: read from what the
// app, GitHub and Linear already told us.
//
// `world` is { panes, spaces, agents, pullRequests, runs }: herdr's live lists, the open pull
// requests the hub holds, and each issue's latest agent run by issue id ({ status, by }).

import { pullRequestTone } from "./rows.js";

// The most pressing agent status first.
const URGENCY = ["blocked", "working", "done", "idle"];
const AGENT_TONE = { working: "working", blocked: "blocked", done: "done", idle: null };
// How a run on the server reads on a row. One that went stale says nothing.
const RUNS = {
  pending: { text: "starting", tone: "working" },
  active: { text: "working", tone: "working" },
  stopping: { text: "stopping", tone: "working" },
  awaitingInput: { text: "needs you", tone: "blocked" },
  error: { text: "failed", tone: "blocked" },
  complete: { text: "done", tone: "done" },
};

// { space, agent, pullRequest, run }, each null when there is none.
export function flightOf(issue, world) {
  const work = workWhere((branch) => isIssueBranch(branch, issue), world);
  const pullRequest = world.pullRequests.find((pr) => isIssueBranch(pr.branch, issue) || mentions(pr.title, issue.identifier)) ?? null;
  return { ...work, pullRequest, run: world.runs[issue.id] ?? null };
}

// The space and the agent on a branch: { space, agent }.
export function workOnBranch(branch, world) {
  return workWhere((other) => other === branch, world);
}

// The same as marks on a row ([{ text, tone }]): its agent's status or its worktree, the Hub
// agent's run, and its pull request.
export function flightMarks(issue, world) {
  const { space, agent, pullRequest, run } = flightOf(issue, world);
  const marks = [];
  if (agent) marks.push({ text: `agent ${agent.status}`, tone: AGENT_TONE[agent.status] });
  else if (space) marks.push({ text: "worktree", tone: null });
  if (run && RUNS[run.status]) marks.push({ text: `${run.by} ${RUNS[run.status].text}`, tone: RUNS[run.status].tone });
  if (pullRequest) marks.push({ text: `#${pullRequest.number}`, tone: pullRequestTone(pullRequest) ?? "accent" });
  return marks;
}

// What can be done with an issue as things stand, for the hints that only then apply
// (keys.js). Work not begun is what can be delegated: no worktree, no pull request.
export function issueSituation(issue, world) {
  const { space, agent, pullRequest, run } = flightOf(issue, world);
  const notBegun = space === null && pullRequest === null;
  return {
    canWork: agent === null,
    hasAgent: agent !== null,
    canDelegate: notBegun && run === null,
    hasPullRequest: pullRequest !== null,
  };
}

// What can be done with a pull request as things stand, for the hints that only then apply.
export function pullRequestSituation(pr, world) {
  const { agent } = workOnBranch(pr.branch, world);
  const open = pr.state === "open";
  return { canWork: open && agent === null, hasAgent: agent !== null, canMerge: open && !pr.draft };
}

// `key` as a whole word in `text`, in any case: "eng-12" is not in "eng-123".
export function mentions(text, key) {
  return new RegExp(`(^|[^a-z0-9])${key}([^0-9]|$)`, "i").test(text ?? "");
}

// Linear's own branch name for the issue, or any branch that carries its key.
export function isIssueBranch(branch, issue) {
  if (!branch) return false;
  return branch === issue.branchName || mentions(branch, issue.identifier);
}

// The space with a pane on a branch `isIt` accepts, and the most pressing agent there.
function workWhere(isIt, world) {
  const there = world.panes.filter((p) => p.branch && isIt(p.branch));
  const tabs = new Set(there.map((p) => p.tab));
  const space = world.spaces.find((s) => s.tabs.some((t) => tabs.has(t.id))) ?? null;
  const agents = world.agents.filter((a) => there.some((p) => p.pane === a.pane));
  const agent = agents.sort((a, b) => URGENCY.indexOf(a.status) - URGENCY.indexOf(b.status))[0] ?? null;
  return { space, agent };
}
