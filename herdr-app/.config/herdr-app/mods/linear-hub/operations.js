// What the hub does with the issues or the pull request a key acts on. Each takes the hub
// (hub.js): its model for what is chosen, and say, fail, task, confirm, close and leaveFor to
// answer. Moving issues to another status is moves.js.

import { exec, run } from "herdr";
import { addComment, startIssue, delegateIssues } from "./linear.js";
import { pullRequestSource } from "./sources.js";
import { flightOf, workOnBranch } from "./flight.js";
import { openWorktree, offerRemoval, whereYouAre, whereRepoIs, fetchBranch, machineOf } from "./worktree.js";
import { HUB_AGENT, issuesArgv, talkArgv, fixReviewArgv, messageAbout } from "./agent.js";

// What `w` does, by the chosen row's kind.
const WORK = { issue: (hub, row, cx) => workOnIssues(hub, [row.issue], cx), pullRequest: workOnPullRequest };
const NOT_STARTED = ["triage", "backlog", "unstarted"];

export function browse(hub, cx) {
  hub.openUrl(hub.model.chosen()?.url, cx);
}

// An issue's pull request, opened in the hub as a list of its own: Enter there is Linear's
// review of it, o is GitHub. It is the one a list already matched to the issue, else the one
// last pushed for the issue's branch.
export function openPullRequest(hub) {
  const [issue] = hub.model.subjects();
  if (!issue) return;
  const known = flightOf(issue, hub.world()).pullRequest;
  hub.model.drill(pullRequestSource(issue.identifier, known?.branch ?? issue.branchName));
}

// Copies what `text` gives for each issue acted on; for a row that isn't one, its URL.
export function yank(hub, text, cx) {
  const issues = hub.model.subjects();
  const copied = issues.length ? issues.map(text).join("\n") : hub.model.chosen()?.url;
  if (!copied) return;
  cx.write_to_clipboard(copied);
  hub.say(issues.length > 1 ? `Copied ${issues.length} issues` : `Copied ${copied}`);
  hub.model.endSelection();
}

export function comment(hub, cx) {
  const [issue] = hub.model.subjects();
  if (!issue) return;
  hub.commentOn = hub.model.chosen();
  hub.prompt.ask("comment", "", cx);
}

export function postComment(hub, text, cx) {
  const row = hub.commentOn;
  if (!text) return;
  hub.task(cx, async () => {
    await addComment(row.issue.id, text);
    hub.say(`Comment added to ${row.issue.identifier}.`);
    await hub.model.readRow(row);
  });
}

// ── agents ─────────────────────────────────────────────────────────────────

// Its worktree with an agent working on it; the agent already at it, when there is one.
export function work(hub, cx) {
  const row = hub.model.chosen();
  WORK[row?.kind]?.(hub, row, cx);
}

// w over a selection: each issue in a worktree of its own, with its own agent. Those with an
// agent at them already are left to it.
export function workEach(hub, cx) {
  const issues = hub.model.subjects().filter((issue) => !flightOf(issue, hub.world()).agent);
  hub.model.endSelection();
  if (issues.length === 0) return hub.fail("Every selected issue has an agent at it already.");
  hub.showWork(named(issues), [...startStep(issues), ...issues.map((issue) => `Making ${issue.identifier}'s worktree, with an agent in it`)]);
  hub.task(cx, async (cx) => {
    const where = whereYouAre();
    const started = await startEach(issues, hub, cx);
    const outcomes = [];
    for (const issue of started) {
      outcomes.push(await openWorktree(where, issue.branchName, issue.identifier, await issuesArgv([issue], machineOf(where))));
      hub.stepDone(cx);
    }
    hub.leaveFor(outcomes.filter(Boolean).join("\n"));
  });
}

// W over a selection: one worktree, on the first issue's branch, with one agent told about them all.
export function workTogether(hub, cx) {
  const issues = hub.model.subjects();
  hub.model.endSelection();
  if (issues.length > 0) workOnIssues(hub, issues, cx);
}

// Asks what to tell the agent in the terminal the hub was opened over about the chosen issues
// or pull request; sendToAgent then sends it.
export function tellAgent(hub, cx) {
  const rows = hub.model.chosenRows().filter((row) => row.issue || row.pullRequest);
  if (rows.length === 0) return;
  if (!hub.cameFrom.agent) return hub.fail("The terminal you opened this from isn't running an agent.");
  hub.tellAbout = rows;
  hub.prompt.ask("tell", "", cx);
}

// What you typed (nothing is fine), then what it is about, into that agent's terminal.
export function sendToAgent(hub, text, cx) {
  const terminal = hub.cameFrom.agent;
  hub.say("Sending to the agent…");
  hub.task(cx, async () => {
    await tell(terminal, await messageAbout(text, hub.tellAbout, terminal));
    hub.leaveFor("");
  });
}

// Hands issues to the Hub agent, which works on the server and answers with a pull request.
export function delegate(hub) {
  const issues = hub.model.subjects();
  if (issues.length === 0) return;
  hub.confirm(`Hand ${named(issues)} to ${HUB_AGENT}? It works on the server and opens a pull request.`, "Delegate", (cx) => {
    hub.task(cx, async (cx) => {
      await delegateIssues(issues.map((issue) => issue.id), HUB_AGENT);
      hub.say(`${named(issues)} handed to ${HUB_AGENT}`);
      hub.model.endSelection();
      hub.refresh(cx);
    });
  });
}

// An issue not started yet that is yours or nobody's becomes In Progress and yours first, as
// Linear does when you copy its branch; someone else's is left as it is. The repo is settled
// first, so Linear isn't touched when there is nowhere to work.
function workOnIssues(hub, issues, cx) {
  const [first] = issues;
  const { agent } = flightOf(first, hub.world());
  if (agent) return showAgent(hub, agent);
  hub.showWork(issues.length === 1 ? `${first.identifier}  ${first.title}` : named(issues), [...startStep(issues), "Making its worktree, with an agent in it"]);
  hub.task(cx, async (cx) => {
    const where = whereYouAre();
    const started = await startEach(issues, hub, cx);
    hub.leaveFor(await openWorktree(where, started[0].branchName, started[0].identifier, await issuesArgv(started, machineOf(where))));
  });
}

function startStep(issues) {
  return issues.some(isYoursToStart) ? ["In Progress and yours in Linear"] : [];
}

// The issues as Linear has them once those yours to start are started; ticks the step when any were.
async function startEach(issues, hub, cx) {
  const started = [];
  for (const issue of issues) started.push(isYoursToStart(issue) ? await startIssue(issue) : issue);
  if (issues.some(isYoursToStart)) hub.stepDone(cx);
  return started;
}

function isYoursToStart(issue) {
  const yours = !issue.assignee || issue.assignee.isMe;
  return yours && NOT_STARTED.includes(issue.state.type);
}

// A pull request's branch in a worktree of its repo, with an agent told to fix the review when
// there is something to fix, else to talk it over.
function workOnPullRequest(hub, row, cx) {
  const pr = row.pullRequest;
  const { agent } = workOnBranch(pr.branch, hub.world());
  if (agent) return showAgent(hub, agent);
  if (pr.state !== "open") return hub.fail(`#${pr.number} is ${pr.state}.`);
  hub.showWork(`#${pr.number}  ${pr.title}`, [`Fetching ${pr.branch}`, "Making its worktree, with an agent in it"]);
  hub.task(cx, async (cx) => {
    const where = await whereRepoIs(pr.repoWithOwner);
    await fetchBranch(where, pr.branch);
    hub.stepDone(cx);
    const argv = hasReviewToFix(pr) ? fixReviewArgv(pr) : await talkArgv([row], machineOf(where));
    hub.leaveFor(await openWorktree(where, pr.branch, `#${pr.number}`, argv));
  });
}

function hasReviewToFix(pr) {
  return pr.decision === "changes requested" || pr.botFindings.length > 0;
}

function showAgent(hub, agent) {
  run("agent.focus", { terminal: agent.address });
  hub.close();
}

// ── pull requests ──────────────────────────────────────────────────────────

// Squashes and merges a pull request (GitHub says no when it isn't ready), then offers to
// remove the worktree that was on its branch.
export function merge(hub) {
  const pr = hub.model.chosen()?.pullRequest;
  if (!pr) return;
  if (pr.state !== "open" || pr.draft) return hub.fail(`#${pr.number} is ${pr.draft ? "a draft" : pr.state}.`);
  hub.confirm(`Squash and merge #${pr.number}: ${pr.title}?`, "Merge", (cx) => {
    hub.say(`Merging #${pr.number}…`);
    hub.task(cx, async (cx) => {
      const r = await exec("gh", ["pr", "merge", pr.url, "--squash"], { timeout: 60000 });
      if (r.code !== 0) throw new Error(`gh: ${r.stderr.trim().split("\n").pop() || `exit ${r.code}`}`);
      hub.say(`Merged #${pr.number}`);
      const { space } = workOnBranch(pr.branch, hub.world());
      if (space) return leaveToRemove(hub, space);
      hub.refresh(cx);
    });
  });
}

// One issue by its key, several by their number.
export function named(issues) {
  return issues.length === 1 ? issues[0].identifier : `${issues.length} issues`;
}

// Closed first, since a dialog opened while the hub is up closes with it.
function leaveToRemove(hub, space) {
  hub.close();
  offerRemoval(space.id);
}

async function tell(terminal, text) {
  const r = await exec("hc", ["send", terminal, text], { timeout: 60000 });
  if (r.code !== 0) throw new Error(`hc send: ${r.stderr.trim().split("\n").pop() || `exit ${r.code}`}`);
}
