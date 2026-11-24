// A row as the document shown beside the list: what it is, then its text. Pure.
//
// A document is { id, facts: [{ text, status, tone, priority, icon }], title, tags: [{ text, color, tone }], properties:
// [{ label, values: [{ text, tone, icon }] }], blocks, loading, empty }. `blocks` are what j/k scroll by, each { markdown } or { image } (a saved
// file's path); `empty` is what to say when there are none. An `icon` is an svg under the app's mods folder.

import { NO_PRIORITY, age, pullRequestFacts, pullRequestIcon, diffSize, commentCount } from "./rows.js";

// An image in markdown: ![caption](address). Parenthesised, so split() keeps each one.
const IMAGE = /(!\[[^\]]*\]\([^)\s]+\))/;
// How each word of a pull request's state looks: a theme tone, beside its icon (rows.js).
const STATUS_LOOKS = { open: { text: "Open", tone: "done" }, draft: { text: "Draft", tone: "muted" }, merged: { text: "Merged", tone: "ansi4" }, closed: { text: "Closed", tone: "muted" } };
// Reviewers by where they are, worst first, with the Linear and reviewer mods' icons.
const REVIEWER_LOOKS = { "changes requested": { icon: "reviewer/changes", tone: "blocked" }, approved: { icon: "linear/icons/check", tone: "done" }, waiting: { icon: "linear/icons/idle", tone: "ansi3" }, commented: { icon: "reviewer/comment", tone: "foreground" }, dismissed: { icon: "linear/icons/cross", tone: "muted" }, pending: { icon: "linear/icons/idle", tone: "muted" } };

// How a kind of row becomes a document, given what was read of it and its marks.
const DOCUMENTS = {
  issue: (row, read, marks) => issueDocument({ ...read, ...row.issue }, marks),
  project: (row, read) => projectDocument({ ...read, ...row.project }),
  pullRequest: (row) => pullRequestDocument(row.pullRequest),
};

// `read` is what reading the row added (an issue's description, comments and saved images, a
// project's overview), an empty object until then; `marks` is what is under way for it in herdr.
export function documentOf(row, read, marks) {
  const make = DOCUMENTS[row.kind] ?? rowDocument;
  return make(row, read, marks);
}

// A branch's issue with its pull request's state on top, as the context pane shows it.
export function contextDocument(issue, pr) {
  const document = issueDocument(issue, []);
  if (!pr) return document;
  const headline = [`**Pull request #${pr.number}**`, pr.state, ...pullRequestFacts(pr).filter((fact) => fact !== pr.state), diffSize(pr)].join(" · ");
  return { ...document, blocks: [{ markdown: headline }, ...reviewBlocks(pr), ...document.blocks] };
}

// Markdown as the blocks a document scrolls by: paragraphs, with a fenced code block kept
// whole, and each image that was saved (`images`: [{ url, path }]) a block of its own.
export function blocksOf(markdown, images = []) {
  return paragraphs(markdown).flatMap((paragraph) => withImages(paragraph, images));
}

function issueDocument(issue, marks) {
  const facts = [{ text: issue.identifier }, { text: issue.state.name, status: issue.state }];
  if (issue.priority !== NO_PRIORITY) facts.push({ text: issue.priorityLabel, priority: issue.priority });
  facts.push({ text: issue.assignee?.displayName ?? "unassigned" });
  if (issue.project) facts.push({ text: issue.project.name });
  const linked = (issue.attachments?.nodes ?? []).map((a) => ({ text: a.title, tone: "accent" }));
  const labels = (issue.labels?.nodes ?? []).map((l) => ({ text: l.name, color: l.color }));
  const comments = (issue.comments?.nodes ?? []).flatMap((comment) => commentBlocks(comment, issue.images));
  const blocks = [...blocksOf(issue.description, issue.images), ...comments];
  return { id: issue.id, facts, title: issue.title, tags: [...marks, { text: issue.branchName }, ...linked, ...labels], properties: [], blocks, loading: issue.description === undefined, empty: "No description." };
}

function projectDocument(project) {
  const facts = [{ text: project.status.name, status: project.status }];
  if (project.priority !== NO_PRIORITY) facts.push({ text: project.priorityLabel, priority: project.priority });
  facts.push({ text: `${Math.round(project.progress * 100)}% done` });
  if (project.lead) facts.push({ text: `led by ${project.lead.displayName}` });
  if (project.targetDate) facts.push({ text: `due ${project.targetDate}` });
  const blocks = [...blocksOf(project.description), ...blocksOf(project.content)];
  return { id: project.id, facts, title: project.name, tags: [], properties: [], blocks, loading: project.content === undefined, empty: "No overview. Enter lists its open issues." };
}

// As Linear's review page: its state, who opened it and its branches above the title, who
// reviews it and its checks under it, the description, then the bots' comments nobody answered.
function pullRequestDocument(pr) {
  const facts = [{ text: `#${pr.number}` }, { ...STATUS_LOOKS[pr.draft ? "draft" : pr.state], icon: pullRequestIcon(pr) }, { text: pr.author, tone: "foreground" }, { text: age(pr.createdAt) }, { text: `+${pr.additions}`, tone: "done" }, { text: `−${pr.deletions}`, tone: "blocked" }, { text: `${pr.base} ← ${pr.branch}` }];
  const blocks = [...blocksOf(pr.body), ...pr.botFindings.flatMap(findingBlocks)];
  return { id: pr.url, facts, title: pr.title, tags: [], properties: pullRequestProperties(pr), blocks, loading: false, empty: "No description." };
}

// A row with nothing more to read than itself: a saved view, a link, a folded group.
function rowDocument(row) {
  return { id: row.id, facts: [{ text: row.detail }], title: row.title, tags: [], properties: [], blocks: [], loading: false, empty: "" };
}

// What a pull request's review turned up: the checks that fail, the findings nobody answered.
function reviewBlocks(pr) {
  return [...failedCheckBlocks(pr), ...pr.botFindings.flatMap(findingBlocks)];
}

function failedCheckBlocks(pr) {
  if (pr.failedChecks.length === 0) return [];
  return [{ markdown: ["**Failing checks**", ...pr.failedChecks.map((name) => `- ${name}`)].join("\n") }];
}

function findingBlocks(finding) {
  return [{ markdown: `**Comment** · \`${finding.path}\`` }, ...blocksOf(finding.text)];
}

// Two rows, Review and Checks; one with nothing to say is left out, as both are for a pull
// request read without its reviews and checks.
function pullRequestProperties(pr) {
  const review = sortedReviewers(pr.reviewers).map((reviewer) => ({ text: reviewer.login, ...REVIEWER_LOOKS[reviewer.state] }));
  const checks = [...checkValues(pr), ...commentValues(pr)];
  return [{ label: "Review", values: review }, { label: "Checks", values: checks }].filter((row) => row.values.length > 0);
}

function sortedReviewers(reviewers) {
  const order = Object.keys(REVIEWER_LOOKS);
  return [...reviewers].sort((a, b) => order.indexOf(a.state) - order.indexOf(b.state));
}

function checkValues(pr) {
  if (pr.checks === "failing") return [{ text: `${pr.failedChecks.join(", ")} failing`, tone: "blocked", icon: "linear/icons/cross" }];
  if (pr.checks === "running") return [{ text: "running", tone: "ansi3", icon: "linear/icons/idle" }];
  if (pr.checks === "passing") return [{ text: `${pr.checkCount} passed`, tone: "done", icon: "linear/icons/check" }];
  return [];
}

function commentValues(pr) {
  if (pr.botFindings.length === 0) return [];
  return [{ text: commentCount(pr.botFindings.length), tone: "ansi3" }];
}

// A comment as blocks: who and when, then what they wrote.
function commentBlocks(comment, images) {
  return [{ markdown: `**${comment.user?.displayName ?? "Linear"}** · ${age(comment.createdAt)}` }, ...blocksOf(comment.body, images)];
}

function paragraphs(markdown) {
  const found = [];
  let current = [];
  let fenced = false;
  for (const line of (markdown ?? "").split("\n")) {
    if (line.trimStart().startsWith("```")) fenced = !fenced;
    if (line.trim() === "" && !fenced) {
      if (current.length) found.push(current.join("\n"));
      current = [];
    } else current.push(line);
  }
  if (current.length) found.push(current.join("\n"));
  return found;
}

// A paragraph cut at each image: the text around them, and each image as the file it was
// saved as. An image that wasn't saved stays as markdown wrote it.
function withImages(paragraph, images) {
  const blocks = paragraph.split(IMAGE).map((part) => savedImage(part, images) ?? { markdown: part.trim() });
  return blocks.filter((block) => block.image || block.markdown);
}

function savedImage(part, images) {
  const saved = images.find((image) => part.startsWith("![") && part.includes(`(${image.url})`));
  return saved ? { image: saved.path } : null;
}
