// Linear's and GitHub's objects as the hub's list rows, and what a list does with rows: filter,
// fold and lay them out under group headings. Pure: no app, no network.
//
// A row is { id, kind, group, color, tone, key, title, detail, url } plus what its kind needs:
// issue rows carry `issue` and project rows `project` (each one's priority is drawn as an icon), pull request rows `pullRequest` and its state's `icon`, view rows
// `viewId`. `kind` decides what Enter does (actions.js). `color` is Linear's own; `tone` names
// a theme color instead (draw.js).

const LINEAR_ORIGIN = "https://linear.app";
// Work under way first, in both orders.
const ISSUE_STATE_ORDER = ["started", "unstarted", "backlog", "triage", "completed", "canceled", "duplicate"];
const PROJECT_STATUS_ORDER = ["started", "planned", "backlog", "paused", "completed", "canceled"];
export const NO_PRIORITY = 0;
// A pull request's state as Linear draws it, an icon under the app's mods folder.
const PULL_REQUEST_ICONS = { open: "linear-hub/icons/pr-open", draft: "linear-hub/icons/pr-draft", merged: "linear-hub/icons/pr-merged", closed: "linear-hub/icons/pr-closed" };

export function issueRows(issues, { showAssignee }) {
  return [...issues].sort(byState).map((issue) => issueRow(issue, showAssignee));
}

export function projectRows(projects) {
  return [...projects].sort(byStatus).map(projectRow);
}

// Favorites in sidebar order: the loose ones, then each folder's under its name.
export function favoriteRows(favorites) {
  const folders = new Map(favorites.filter((f) => f.type === "folder").map((f) => [f.id, f]));
  const folderOf = (f) => folders.get(f.parent?.id) ?? null;
  const inOrder = favorites.filter((f) => f.type !== "folder").sort((a, b) => favoriteOrder(a, b, folderOf));
  return inOrder.map((f) => ({ ...favoriteRow(f), id: f.id, group: folderOf(f)?.folderName ?? "Favorites" }));
}

// What a reviewer wants at a glance: is it red, was it approved, did a bot ask something.
// What the list already says is left out: the state its group is named for, and the
// repository unless the list has more than one (`showRepo`).
export function pullRequestRow(group, pr, showRepo, now = Date.now()) {
  const facts = pullRequestFacts(pr).filter((fact) => fact !== group.toLowerCase());
  const repo = showRepo ? [pr.repo] : [];
  const detail = [...facts, diffSize(pr), ...repo, age(pr.updatedAt, now)].join(" · ");
  return { id: pr.url, kind: "pullRequest", group, color: null, tone: pullRequestTone(pr), icon: pullRequestIcon(pr), key: `#${pr.number}`, title: pr.title, detail, url: pr.url, pullRequest: pr };
}

export function pullRequestIcon(pr) {
  return PULL_REQUEST_ICONS[pr.draft ? "draft" : pr.state];
}

// What stands out about a pull request, worst first; passing checks and no decision say nothing.
export function pullRequestFacts(pr) {
  const facts = [];
  if (pr.state !== "open") facts.push(pr.state);
  if (pr.draft) facts.push("draft");
  if (pr.checks && pr.checks !== "passing") facts.push(`checks ${pr.checks}`);
  if (pr.decision) facts.push(pr.decision);
  if (pr.botFindings.length) facts.push(commentCount(pr.botFindings.length));
  return facts;
}

export function pullRequestTone(pr) {
  if (pr.checks === "failing" || pr.decision === "changes requested") return "blocked";
  if (pr.checks === "running") return "ansi3";
  if (pr.state === "merged") return "ansi4";
  if (pr.state === "open" && !pr.draft) return "done";
  return null;
}

// The bots' comments nobody answered, counted.
export function commentCount(count) {
  return `${count} open ${count === 1 ? "comment" : "comments"}`;
}

export function diffSize(pr) {
  return `+${pr.additions} -${pr.deletions}`;
}

// Rows as they will be once these issues are in `state`, to show before Linear answers. A
// list grouped by state is put back in its order; any other keeps its own.
export function rowsWithState(rows, issueIds, state) {
  const moved = rows.map((row) => (issueIds.includes(row.issue?.id) ? inState(row, state) : row));
  return rows.every(isGroupedByState) ? moved.sort((a, b) => byState(a.issue, b.issue)) : moved;
}

// Vim's smartcase: a needle with a capital matches case, any other ignores it.
export function filterRows(rows, needle) {
  const text = needle.trim();
  if (!text) return rows;
  const exact = /[A-Z]/.test(text);
  const fold = (s) => (exact ? s : s.toLowerCase());
  return rows.filter((r) => fold(`${r.key} ${r.title} ${r.detail} ${r.group}`).includes(fold(text)));
}

// Rows with each folded group shrunk to one row that stands for it.
export function foldRows(rows, folded) {
  const shown = [];
  for (const row of rows) {
    if (!folded.includes(row.group)) shown.push(row);
    else if (shown[shown.length - 1]?.id !== foldId(row.group)) shown.push(foldRow(row, rows.filter((r) => r.group === row.group).length));
  }
  return shown;
}

export function foldId(group) {
  return `fold:${group}`;
}

// What the list draws: a heading where the group changes, then its rows (a folded group is
// its own heading). `rowAt[i]` is where row i landed, for scrolling to it.
export function listEntries(rows) {
  const entries = [];
  const rowAt = [];
  rows.forEach((row, index) => {
    const opensGroup = row.group !== rows[index - 1]?.group && row.kind !== "fold";
    if (opensGroup) entries.push({ heading: row.group, count: rows.filter((r) => r.group === row.group).length });
    rowAt[index] = entries.length;
    entries.push({ row, index });
  });
  return { entries, rowAt };
}

// The row that was chosen, found again after a reload moved things; else the nearest that fits.
export function keepCursor(rows, chosenId, fallback) {
  const found = rows.findIndex((r) => r.id === chosenId);
  if (found >= 0) return found;
  return Math.max(0, Math.min(fallback, rows.length - 1));
}

export function age(iso, now = Date.now()) {
  const minutes = Math.floor((now - Date.parse(iso)) / 60000);
  if (minutes < 1) return "now";
  if (minutes < 60) return `${minutes}m`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h`;
  const days = Math.floor(hours / 24);
  if (days < 60) return `${days}d`;
  return `${Math.floor(days / 30)}mo`;
}

function issueRow(issue, showAssignee) {
  const parts = [];
  if (showAssignee) parts.push(issue.assignee?.displayName ?? "unassigned");
  parts.push(age(issue.updatedAt));
  return { id: issue.id, kind: "issue", group: issue.state.name, color: issue.state.color, tone: null, key: issue.identifier, title: issue.title, detail: parts.join(" · "), url: issue.url, issue };
}

function inState(row, state) {
  const group = isGroupedByState(row) ? state.name : row.group;
  return { ...row, issue: { ...row.issue, state }, color: state.color, group };
}

function isGroupedByState(row) {
  return row.kind === "issue" && row.group === row.issue.state.name;
}

function projectRow(project) {
  const parts = [project.lead?.displayName, project.targetDate].filter(Boolean);
  return { id: project.id, kind: "project", group: project.status.name, color: project.status.color, tone: null, key: `${Math.round(project.progress * 100)}%`, title: project.name, detail: parts.join(" · "), url: project.url, project };
}

// A favorite the hub can open itself becomes that kind of row; anything else opens in Linear.
function favoriteRow(favorite) {
  if (favorite.issue) return issueRow(favorite.issue, true);
  if (favorite.project) return projectRow(favorite.project);
  const url = absoluteUrl(favorite.url);
  if (favorite.customView) return viewRow(favorite.customView, url);
  return { kind: "link", color: null, tone: null, key: "", title: favorite.title, detail: favorite.detail ?? favorite.type, url };
}

function viewRow(view, url) {
  const projects = view.modelName === "Project";
  return { kind: projects ? "projectView" : "issueView", color: null, tone: null, key: "view", title: view.name, detail: projects ? "projects" : "issues", url, viewId: view.id };
}

function foldRow(first, count) {
  return { id: foldId(first.group), kind: "fold", group: first.group, color: first.color, tone: first.tone, key: "", title: first.group, detail: `${count} folded`, url: null };
}

function favoriteOrder(a, b, folderOf) {
  const [folderA, folderB] = [folderOf(a), folderOf(b)];
  if (!folderA !== !folderB) return folderA ? 1 : -1;
  return (folderA?.sortOrder ?? 0) - (folderB?.sortOrder ?? 0) || a.sortOrder - b.sortOrder;
}

function absoluteUrl(url) {
  if (!url) return null;
  return url.startsWith("/") ? `${LINEAR_ORIGIN}${url}` : url;
}

function byState(a, b) {
  return ISSUE_STATE_ORDER.indexOf(a.state.type) - ISSUE_STATE_ORDER.indexOf(b.state.type) || a.state.position - b.state.position;
}

function byStatus(a, b) {
  return PROJECT_STATUS_ORDER.indexOf(a.status.type) - PROJECT_STATUS_ORDER.indexOf(b.status.type) || a.status.position - b.status.position;
}
