// Linear's Reviews page: its two views and their groups. Linear's API has no review queue, and
// its page mirrors GitHub's, so GitHub is asked through gh: one GraphQL request per view. Only
// the pull requests Linear follows are kept: those it left its link on.

import { exec } from "herdr";
import { pullRequestRow } from "./rows.js";

// A pull request shows in the first group of its view that has it. A `folded` group starts
// shut, as Linear's own; a `full` one is asked for what a reviewer needs to see (checks, threads).
export const REVIEW_VIEWS = [
  {
    id: "toReview",
    name: "To review",
    groups: [
      { name: "Needs your review", alias: "needs", search: "is:open review-requested:@me", full: true, folded: false },
      { name: "You're reviewing", alias: "reviewing", search: "is:open reviewed-by:@me -author:@me", full: true, folded: false },
      { name: "Done", alias: "done", search: "is:closed reviewed-by:@me -author:@me", full: false, folded: true },
    ],
  },
  {
    id: "created",
    name: "Created",
    groups: [
      { name: "Open", alias: "open", search: "is:open author:@me", full: true, folded: false },
      { name: "Merged", alias: "merged", search: "is:merged author:@me", full: false, folded: true },
      { name: "Closed", alias: "closed", search: "is:closed is:unmerged author:@me", full: false, folded: true },
    ],
  },
];
const OPEN_LIMIT = 50;
const PAST_LIMIT = 20;
const BRIEF = `fragment Brief on PullRequest {
  number title url state isDraft createdAt updatedAt additions deletions body headRefName baseRefName
  author { login }
  repository { name nameWithOwner }
  comments(first: 5) { nodes { body } }
}`;
const FULL = `fragment Full on PullRequest {
  ...Brief reviewDecision
  reviewRequests(first: 20) { nodes { requestedReviewer { ... on User { login } ... on Team { login: name } } } }
  latestReviews(first: 20) { nodes { state author { login } } }
  reviewThreads(first: 50) { nodes { isResolved path comments(first: 1) { totalCount nodes { author { __typename } body } } } }
  commits(last: 1) { nodes { commit { statusCheckRollup { state contexts(first: 100) { nodes {
    __typename ... on CheckRun { name conclusion } ... on StatusContext { context state }
  } } } } } }
}`;
// Linear leaves a link to its own review of a pull request in its first comment on it.
const LINEAR_REVIEW = /https:\/\/linear\.app\/[\w-]+\/review\/[\w-]+/;
const CHECKS = { SUCCESS: "passing", FAILURE: "failing", ERROR: "failing", PENDING: "running", EXPECTED: "running" };
const DECISIONS = { APPROVED: "approved", CHANGES_REQUESTED: "changes requested" };
const REVIEWS = { APPROVED: "approved", CHANGES_REQUESTED: "changes requested", COMMENTED: "commented", DISMISSED: "dismissed", PENDING: "pending" };
const FAILED = new Set(["FAILURE", "ERROR", "TIMED_OUT", "STARTUP_FAILURE", "ACTION_REQUIRED"]);
const BODY_LIMIT = 8000;
const FINDING_LIMIT = 1500;

// The rows of one of Linear's review views.
export async function reviewRows(view) {
  const found = await github(queryFor(view));
  return groupRows(view, view.groups.map((group) => found[group.alias].nodes.map(pullRequest).filter((pr) => pr.reviewUrl)));
}

// The pull request a branch was last pushed for, with what a reviewer needs; null without one.
export async function pullRequestOnBranch(branch) {
  const search = JSON.stringify(`is:pr head:${branch} sort:updated`);
  const found = await github(`${BRIEF} ${FULL} query { onBranch: search(query: ${search}, type: ISSUE, first: 1) { nodes { ...Full } } }`);
  const [node] = found.onBranch.nodes;
  return node ? pullRequest(node) : null;
}

// Rows in group order, each pull request once.
export function groupRows(view, pullRequests) {
  const showRepo = new Set(pullRequests.flat().map((pr) => pr.repo)).size > 1;
  const seen = new Set();
  const rows = [];
  view.groups.forEach((group, i) => {
    for (const pr of pullRequests[i]) {
      if (seen.has(pr.url)) continue;
      seen.add(pr.url);
      rows.push(pullRequestRow(group.name, pr, showRepo));
    }
  });
  return rows;
}

// GitHub's pull request as what the hub keeps of it. A brief one has no checks or threads.
export function pullRequest(node) {
  const said = [node.body, ...node.comments.nodes.map((c) => c.body)].join(" ");
  const rollup = node.commits?.nodes[0]?.commit.statusCheckRollup;
  return {
    number: node.number,
    title: node.title,
    url: node.url,
    state: node.state.toLowerCase(),
    repo: node.repository.name,
    repoWithOwner: node.repository.nameWithOwner,
    author: loginOf(node.author),
    createdAt: node.createdAt,
    branch: node.headRefName,
    base: node.baseRefName,
    draft: node.isDraft,
    updatedAt: node.updatedAt,
    decision: DECISIONS[node.reviewDecision] ?? null,
    reviewers: reviewers(node),
    checks: CHECKS[rollup?.state] ?? null,
    checkCount: rollup?.contexts.nodes.length ?? 0,
    failedChecks: (rollup?.contexts.nodes ?? []).filter(hasFailed).map((check) => check.name ?? check.context),
    additions: node.additions,
    deletions: node.deletions,
    botFindings: (node.reviewThreads?.nodes ?? []).filter(isUnansweredBotThread).map(finding),
    reviewUrl: said.match(LINEAR_REVIEW)?.[0] ?? null,
    body: node.body.slice(0, BODY_LIMIT),
  };
}

async function github(query) {
  const r = await exec("gh", ["api", "graphql", "-f", `query=${query}`]);
  if (r.code !== 0) throw new Error(`gh: ${r.stderr.trim().split("\n").pop() || `exit ${r.code}`}`);
  return JSON.parse(r.stdout).data;
}

function queryFor(view) {
  const searches = view.groups.map((group) => {
    const [fields, limit] = group.full ? ["Full", OPEN_LIMIT] : ["Brief", PAST_LIMIT];
    return `${group.alias}: search(query: "is:pr ${group.search} sort:updated", type: ISSUE, first: ${limit}) { nodes { ...${fields} } }`;
  });
  return `${BRIEF} ${FULL} query { ${searches.join(" ")} }`;
}

// Who was asked and hasn't answered yet, then who answered and how. A brief one has none.
function reviewers(node) {
  const waiting = (node.reviewRequests?.nodes ?? []).map((request) => request.requestedReviewer?.login).filter(Boolean);
  const answered = (node.latestReviews?.nodes ?? []).filter((review) => !waiting.includes(loginOf(review.author)));
  return [...waiting.map((login) => ({ login, state: "waiting" })), ...answered.map((review) => ({ login: loginOf(review.author), state: REVIEWS[review.state] }))];
}

// GitHub answers null for a deleted account and shows it as "ghost".
function loginOf(actor) {
  return actor?.login ?? "ghost";
}

// A check run reports its conclusion, a commit status its state.
function hasFailed(check) {
  return FAILED.has(check.conclusion ?? check.state);
}

// What a bot said and where; its badges are HTML the preview can't draw.
function finding(thread) {
  const text = thread.comments.nodes[0].body.replace(/<[^>]+>/g, "").trim();
  return { path: thread.path, text: text.slice(0, FINDING_LIMIT) };
}

// A review thread a bot opened that nobody has answered or resolved.
function isUnansweredBotThread(thread) {
  return !thread.isResolved && thread.comments.totalCount === 1 && thread.comments.nodes[0]?.author?.__typename === "Bot";
}
