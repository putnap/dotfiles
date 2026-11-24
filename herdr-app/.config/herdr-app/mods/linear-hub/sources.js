// Every list the hub shows, as a source: { key, title, linear, empty, load } and, as needed,
// `folded` (the groups that start shut) and `count` (what its tab counts, when not every row).
// `key` names its rows in the cache, `linear` says whether it needs the Linear sign-in, `load`
// resolves rows.

import { myIssues, projects, projectIssues, viewIssues, favorites, findIssues } from "./linear.js";
import { REVIEW_VIEWS, reviewRows, pullRequestOnBranch } from "./reviews.js";
import { issueRows, projectRows, favoriteRows, pullRequestRow } from "./rows.js";

const MY_ISSUES = { key: "mine", title: "My issues", linear: true, empty: "No open issues assigned to you.", load: async () => issueRows(await myIssues(), { showAssignee: false }) };
const FAVORITES = { key: "favorites", title: "Favorites", linear: true, empty: "No favorites in Linear yet.", load: async () => favoriteRows(await favorites()) };

// The tabs, in order; each one's `source` is handed the view it is on. A tab's chips are its
// views: its own `chips`, or its `home` followed by the saved views Linear pins on its `page`.
// A tab with a `viewName` is that one saved view, whichever page Linear pins it on.
export const TABS = [
  { id: "issues", label: "Issues", page: "teamIssues", home: { id: null, name: "My issues" }, source: (view) => (view.id ? issueView(view.id, view.name) : MY_ISSUES) },
  { id: "reviews", label: "Reviews", chips: REVIEW_VIEWS, source: reviewSource },
  { id: "oncall", label: "On-call", viewName: "On-call", source: (view) => (view.id ? issueView(view.id, view.name) : missingView(view.name)) },
  { id: "projects", label: "Projects", page: "projects", home: { id: null, name: "All projects" }, source: (view) => projectList(view.id, view.name) },
  { id: "favorites", label: "Favorites", source: () => FAVORITES },
];

// What Enter on a row opens as a list of its own, by the row's kind. Kinds not here don't drill.
const DRILLS = {
  project: (row) => ({ key: `project:${row.project.id}`, title: row.title, linear: true, empty: "No open issues in this project.", load: async () => issueRows(await projectIssues(row.project.id), { showAssignee: true }) }),
  issueView: (row) => issueView(row.viewId, row.title),
  projectView: (row) => projectList(row.viewId, row.title),
};

export function drillSource(row) {
  const drill = DRILLS[row.kind];
  return drill ? drill(row) : null;
}

// What the whole workspace has for `text`: an issue's key or number, else words.
export function findSource(text) {
  return { key: `find:${text}`, title: `"${text}" in Linear`, linear: true, empty: `Nothing in Linear matches "${text}".`, load: async () => issueRows(await findIssues(text), { showAssignee: true }) };
}

// The pull request last pushed for `branch`, as a list of one, named for the issue it is for.
export function pullRequestSource(issueKey, branch) {
  return { key: `pullRequest:${branch}`, title: `${issueKey}'s pull request`, linear: false, empty: `No pull request was pushed for ${branch}.`, load: async () => pullRequestRows(await pullRequestOnBranch(branch)) };
}

// One of Linear's review views. Its tab counts what waits on you: the first group's rows.
function reviewSource(view) {
  const [waiting, ...rest] = view.groups;
  return {
    key: `reviews:${view.id}`,
    title: view.name,
    linear: false,
    empty: "No pull requests here.",
    folded: rest.filter((group) => group.folded).map((group) => group.name),
    count: (rows) => rows.filter((row) => row.group === waiting.name).length,
    load: () => reviewRows(view),
  };
}

function pullRequestRows(pullRequest) {
  return pullRequest ? [pullRequestRow("Pull request", pullRequest, true)] : [];
}

// A tab whose saved view Linear doesn't have (or hasn't told us of yet) lists nothing, and says why.
function missingView(name) {
  return { key: `view:missing:${name}`, title: name, linear: true, empty: `Linear has no pinned view named "${name}".`, load: async () => [] };
}

function issueView(viewId, title) {
  return { key: `view:${viewId}`, title, linear: true, empty: "No issues in this view.", load: async () => issueRows(await viewIssues(viewId), { showAssignee: true }) };
}

// A saved view's projects; every open project when `viewId` is null.
function projectList(viewId, title) {
  return { key: `projects:${viewId ?? "all"}`, title, linear: true, empty: "No projects in this view.", load: async () => projectRows(await projects(viewId)) };
}
