// Moving issues to another status. A move is shown before Linear answers, remembered so `.` can
// repeat it on other issues, and kept as it was so `u` can put it back. Each takes the hub.

import { BATCH_LIMIT, teamStates, setIssuesState } from "./linear.js";
import { named } from "./operations.js";

// The statuses of the team whose issues are acted on; choosing one moves them all.
export function statusMenu(hub, cx) {
  const issues = movable(hub);
  if (!issues) return;
  hub.task(cx, async () => {
    const states = await statesOf(issues[0].team.id);
    const current = issues.length === 1 ? issues[0].state.id : null;
    const items = states.map((s) => ({ label: s.name, status: s, current: s.id === current, run: (cx) => move(hub, issues, s, cx) }));
    hub.menu = { title: `Move ${named(issues)} to`, items, at: Math.max(0, items.findIndex((item) => item.current)) };
  });
}

// The last move again, on the issues now acted on: to their team's status of the same name.
export function repeatMove(hub, cx) {
  if (!hub.lastMove) return hub.fail("Nothing to repeat yet; c moves an issue.");
  const issues = movable(hub);
  if (!issues) return;
  hub.task(cx, async (cx) => {
    const state = (await statesOf(issues[0].team.id)).find((s) => s.name === hub.lastMove.to);
    if (state) move(hub, issues, state, cx);
    else hub.fail(`This team has no ${hub.lastMove.to} status.`);
  });
}

// Puts the last move's issues back in the statuses they had.
export function undoMove(hub, cx) {
  const last = hub.lastMove;
  if (!last?.was.length) return hub.fail("Nothing to undo.");
  hub.lastMove = { ...last, was: [] };
  const states = [...new Map(last.was.map((before) => [before.state.id, before.state])).values()];
  for (const state of states) send(hub, last.was.filter((before) => before.state.id === state.id).map((before) => before.issue), state, cx);
  hub.say(`${named(last.was.map((before) => before.issue))} back as ${last.was.length === 1 ? "it was" : "they were"}`);
}

// The issues acted on, when Linear can move them together; else says why not and answers null.
function movable(hub) {
  const issues = hub.model.subjects();
  if (issues.length === 0) return null;
  if (issues.length > BATCH_LIMIT) return refuse(hub, `Linear moves at most ${BATCH_LIMIT} issues at once.`);
  if (new Set(issues.map((issue) => issue.team.id)).size > 1) return refuse(hub, "Select issues of one team: each team has its own statuses.");
  return issues;
}

function refuse(hub, why) {
  hub.fail(why);
  return null;
}

function move(hub, issues, state, cx) {
  hub.lastMove = { to: state.name, was: issues.map((issue) => ({ issue, state: issue.state })) };
  send(hub, issues, state, cx);
  hub.say(`${named(issues)} moved to ${state.name} (u undoes, . repeats)`);
}

// Shown at once, then Linear is told. The lists are read again whether it took the move or
// not, so a refused one shows as it really is.
function send(hub, issues, state, cx) {
  const ids = issues.map((issue) => issue.id);
  hub.model.showInState(ids, state);
  hub.task(cx, async (cx) => {
    try {
      await setIssuesState(ids, state.id);
    } finally {
      hub.refresh(cx);
    }
  });
}

// Each team's statuses, kept while the hub is open: they rarely change, and a status menu or a
// repeat shouldn't wait for them twice.
const teamStatuses = new Map();

async function statesOf(teamId) {
  if (!teamStatuses.has(teamId)) teamStatuses.set(teamId, await teamStates(teamId));
  return teamStatuses.get(teamId);
}
