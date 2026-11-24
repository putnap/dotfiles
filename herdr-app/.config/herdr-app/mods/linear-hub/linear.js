// What the hub asks Linear's GraphQL API, signed in through auth.js. Everything comes back as
// Linear's own objects; rows.js turns them into list rows.

import { accessToken, forgetKnownTokens, SignedOut } from "./auth.js";

const GRAPHQL_URL = "https://api.linear.app/graphql";
// The most rows Linear hands over at once; a list this long has more that aren't shown.
export const PAGE_LIMIT = 250;
// The most issues Linear changes in one request.
export const BATCH_LIMIT = 50;
// A workflow's states as Linear lists them: by kind, then the team's order within one.
const STATE_TYPES = ["triage", "backlog", "unstarted", "started", "completed", "canceled", "duplicate"];
const OPEN_ISSUES = `{ state: { type: { nin: ["completed", "canceled", "duplicate"] } } }`;
const OPEN_PROJECTS = `{ status: { type: { nin: ["completed", "canceled"] } } }`;
const FINISHED_RUN_NEWS_MS = 24 * 3600 * 1000;
const ISSUE_KEY = /^([A-Za-z][A-Za-z0-9]*)-(\d+)$/;

const ISSUE = `fragment IssueFields on Issue {
  id identifier title url priority priorityLabel branchName updatedAt
  state { id name type color position }
  assignee { id displayName isMe }
  team { id key }
  project { id name }
}`;
const PROJECT = `fragment ProjectFields on Project {
  id name url progress targetDate priority priorityLabel
  status { name type color position }
  lead { displayName }
}`;

// Every request, by name: one place to read what the hub asks, and what a schema check walks.
export const QUERIES = {
  myIssues: `${ISSUE} query { viewer { assignedIssues(first: ${PAGE_LIMIT}, orderBy: updatedAt, filter: ${OPEN_ISSUES}) { nodes { ...IssueFields } } } }`,
  issue: `${ISSUE} query($id: String!) { issue(id: $id) {
    ...IssueFields description
    labels { nodes { name color } }
    attachments { nodes { title url sourceType } }
    comments(first: 50) { nodes { id body createdAt user { displayName } } }
  } }`,
  findIssues: `${ISSUE} query($filter: IssueFilter!) { issues(first: 50, orderBy: updatedAt, filter: $filter) { nodes { ...IssueFields } } }`,
  savedViews: `query { customViews(first: 100, filter: { hasFacet: true }) { nodes { id name facet { sortOrder sourcePage sourceTeam { key } } } } }`,
  project: `${PROJECT} query($id: String!) { project(id: $id) { ...ProjectFields description content } }`,
  projects: `${PROJECT} query { projects(first: ${PAGE_LIMIT}, orderBy: updatedAt, filter: ${OPEN_PROJECTS}) { nodes { ...ProjectFields } } }`,
  viewProjects: `${PROJECT} query($id: String!) { customView(id: $id) { projects(first: ${PAGE_LIMIT}) { nodes { ...ProjectFields } } } }`,
  projectIssues: `${ISSUE} query($id: String!) { project(id: $id) { issues(first: ${PAGE_LIMIT}, orderBy: updatedAt, filter: ${OPEN_ISSUES}) { nodes { ...IssueFields } } } }`,
  viewIssues: `${ISSUE} query($id: String!) { customView(id: $id) { issues(first: ${PAGE_LIMIT}, orderBy: updatedAt, filter: ${OPEN_ISSUES}) { nodes { ...IssueFields } } } }`,
  favorites: `${ISSUE} ${PROJECT} query { favorites(first: 100) { nodes {
    id type title detail url sortOrder folderName parent { id }
    issue { ...IssueFields } project { ...ProjectFields } customView { id name modelName }
  } } }`,
  teamStates: `query($id: String!) { team(id: $id) { states { nodes { id name type color position } } } }`,
  viewer: `query { viewer { id } }`,
  updateIssue: `${ISSUE} mutation($id: String!, $input: IssueUpdateInput!) { issueUpdate(id: $id, input: $input) { issue { ...IssueFields } } }`,
  updateIssues: `${ISSUE} mutation($ids: [UUID!]!, $input: IssueUpdateInput!) { issueBatchUpdate(ids: $ids, input: $input) { issues { ...IssueFields } } }`,
  appUsers: `query { users(first: 100, filter: { app: { eq: true } }) { nodes { id displayName active } } }`,
  agentRuns: `query { agentSessions(first: 100, orderBy: updatedAt) { nodes { status updatedAt issue { id } appUser { displayName } } } }`,
  issueOnBranch: `query($branch: String!) { issueVcsBranchSearch(branchName: $branch) { id } }`,
  comment: `mutation($input: CommentCreateInput!) { commentCreate(input: $input) { success } }`,
};

export async function myIssues() {
  return (await ask("myIssues")).viewer.assignedIssues.nodes;
}

// An issue with what its screen adds: description, labels, linked pull requests, comments
// (oldest first).
export async function issue(id) {
  const found = (await ask("issue", { id })).issue;
  found.comments.nodes.sort((a, b) => a.createdAt.localeCompare(b.createdAt));
  return found;
}

// A project with what its preview adds: its summary and overview.
export async function project(id) {
  return (await ask("project", { id })).project;
}

// Issues anywhere in the workspace, done ones too: by key ("ENG-123"), by number ("123", in
// any team), else by what their text holds.
export async function findIssues(text) {
  return (await ask("findIssues", { filter: findFilter(text) })).issues.nodes;
}

// The saved views Linear pins as chips on its pages, in its order: { id, name, page }. A page
// is "projects" (the workspace's Projects; a team's own are left out) or "teamIssues".
export async function savedViews() {
  const views = (await ask("savedViews")).customViews.nodes;
  const pinned = views.filter((v) => v.facet.sourcePage !== "projects" || !v.facet.sourceTeam);
  return pinned.sort((a, b) => a.facet.sortOrder - b.facet.sortOrder).map((v) => ({ id: v.id, name: v.name, page: v.facet.sourcePage }));
}

// A saved view's projects; every open project when `viewId` is null.
export async function projects(viewId) {
  if (!viewId) return (await ask("projects")).projects.nodes;
  return (await ask("viewProjects", { id: viewId })).customView.projects.nodes;
}

export async function projectIssues(id) {
  return (await ask("projectIssues", { id })).project.issues.nodes;
}

// A saved view's open issues: like every issue list here, without what is already done.
export async function viewIssues(id) {
  return (await ask("viewIssues", { id })).customView.issues.nodes;
}

export async function favorites() {
  return (await ask("favorites")).favorites.nodes;
}

// A team's workflow states, in the order Linear's status menu has them.
export async function teamStates(teamId) {
  const states = (await ask("teamStates", { id: teamId })).team.states.nodes;
  return states.sort((a, b) => STATE_TYPES.indexOf(a.type) - STATE_TYPES.indexOf(b.type) || a.position - b.position);
}

// Moves issues of one team to a state.
export async function setIssuesState(issueIds, stateId) {
  await ask("updateIssues", { ids: issueIds, input: { stateId } });
}

// Hands issues to an agent of the workspace, by its name: Linear then starts its run on each.
export async function delegateIssues(issueIds, agentName) {
  const agents = (await ask("appUsers")).users.nodes;
  const agent = agents.find((user) => user.active && user.displayName === agentName);
  if (!agent) throw new Error(`Linear has no agent named ${agentName}`);
  await ask("updateIssues", { ids: issueIds, input: { delegateId: agent.id } });
}

// Each issue's latest agent run, by issue id: { status, by }. A finished run is news for a day.
export async function agentRuns() {
  const sessions = (await ask("agentRuns")).agentSessions.nodes.filter((session) => session.issue && isNews(session));
  const oldestFirst = sessions.sort((a, b) => a.updatedAt.localeCompare(b.updatedAt));
  return Object.fromEntries(oldestFirst.map((session) => [session.issue.id, { status: session.status, by: session.appUser.displayName }]));
}

function isNews(session) {
  return session.status !== "complete" || Date.now() - Date.parse(session.updatedAt) < FINISHED_RUN_NEWS_MS;
}

// The id of the issue a branch belongs to, as Linear matches branch names; null when none.
export async function issueIdOnBranch(branch) {
  return (await ask("issueOnBranch", { branch })).issueVcsBranchSearch?.id ?? null;
}

// In Progress and yours: the team's first started state (a started issue keeps its own), and
// assigned to you when nobody has it.
export async function startIssue(issue) {
  const input = {};
  if (issue.state.type !== "started") input.stateId = firstStarted(await teamStates(issue.team.id)).id;
  if (!issue.assignee) input.assigneeId = (await ask("viewer")).viewer.id;
  if (Object.keys(input).length === 0) return issue;
  return (await ask("updateIssue", { id: issue.id, input })).issueUpdate.issue;
}

export async function addComment(issueId, body) {
  await ask("comment", { input: { issueId, body } });
}

async function ask(name, variables = {}) {
  const token = await accessToken();
  const res = await fetch(GRAPHQL_URL, { method: "POST", headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` }, body: JSON.stringify({ query: QUERIES[name], variables }) });
  if (res.status === 401) return rejectedToken();
  const body = await res.json().catch(() => null);
  if (!body) throw new Error(`Linear answered HTTP ${res.status}`);
  if (body.errors?.length) throw new Error(`Linear: ${body.errors[0].message}`);
  return body.data;
}

function rejectedToken() {
  forgetKnownTokens();
  throw new SignedOut("Linear no longer accepts the sign-in; connect again");
}

export function findFilter(text) {
  const key = ISSUE_KEY.exec(text);
  if (key) return { number: { eq: Number(key[2]) }, team: { key: { eqIgnoreCase: key[1] } } };
  if (/^\d+$/.test(text)) return { number: { eq: Number(text) } };
  return { searchableContent: { contains: text } };
}

function firstStarted(states) {
  const started = states.find((s) => s.type === "started");
  if (!started) throw new Error("this team has no started state");
  return started;
}
