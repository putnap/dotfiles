#!/usr/bin/env bash
# herdr-app's "Ready for review" (mods/tree/ready.js, projects.js): a chat that stops working is
# ready, and stays ready while you look at it, until you have looked a few seconds and moved on (a
# glance passing through doesn't count; never looked at, it stays), it works again (you replied),
# its pull request merges or closes while it waits, or its check is clicked. A chat Herdr says is done is ready from the first look on the sidebar; a dismissed one
# is idle though Herdr still says done.
# Runs the modules in node with "herdr" stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-tree-ready.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/herdr.mjs" <<'STUB'
const store = {};
export const shared = (key) => store[key] ?? null;
export const setShared = (key, value) => { store[key] = JSON.parse(JSON.stringify(value)); };
export const terminals = () => [];
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
registerHooks({ resolve: (s, c, n) => s === "herdr" ? { url: "file://$scratch/herdr.mjs", shortCircuit: true } : n(s, c) });
const ready = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/ready.js");
const { projectRows } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/projects.js");
const MINUTE = 60 * 1000;
let before = null;
// One render: the chats' statuses (and pull requests), the one looked at, the time.
function render(statuses, here, now, pullRequests = {}) {
  const running = Object.fromEntries(Object.entries(statuses).map(([a, status]) => [a, { status, pullRequest: pullRequests[a] ?? null }]));
  ready.followReady(running, before, here, now);
  before = statuses;
}
const isReady = (address, status) => ready.isReady(ready.savedReady()[address], status);

render({ t1: "done", t2: "idle", t3: "working", t4: "working" }, null, 0);
assert.deepEqual([isReady("t1", "done"), isReady("t2", "idle")], [true, false], "first seen: Herdr's done is ready, idle isn't");

const SECOND = 1000;
render({ t1: "done", t2: "idle", t3: "idle", t4: "idle" }, "t3", 1 * MINUTE);
assert.ok(isReady("t3", "idle"), "it stopped working while you looked: ready all the same");
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle" }, "t1", 2 * MINUTE);
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle" }, "t1", 2 * MINUTE + 10 * SECOND);
assert.ok(isReady("t1", "idle"), "looking at it keeps it ready");
assert.ok(!isReady("t3", "idle"), "looked at for a minute and left, it is reviewed");
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle" }, "t4", 2 * MINUTE + 11 * SECOND);
assert.ok(!isReady("t1", "idle"), "left after ten seconds, so is this one");
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle" }, null, 2 * MINUTE + 12 * SECOND);
assert.ok(isReady("t4", "idle"), "passed through in a second, it is still ready");
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle" }, null, 600 * MINUTE);
assert.ok(isReady("t4", "idle"), "never looked at, it stays ready");

render({ t1: "idle", t2: "idle", t3: "idle", t4: "working" }, null, 601 * MINUTE);
assert.ok(!isReady("t4", "working"), "you replied: it works again");
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle" }, null, 602 * MINUTE);
assert.ok(isReady("t4", "idle"), "and once it stops, it is ready again");

render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle" }, null, 603 * MINUTE, { t4: "merged" });
assert.ok(!isReady("t4", "idle"), "its pull request merged: it settles");
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle", t7: "working" }, null, 603.5 * MINUTE, { t7: "merged" });
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle", t7: "idle" }, null, 603.6 * MINUTE, { t7: "merged" });
assert.ok(isReady("t7", "idle"), "asked for more after its merge, it is ready when it stops");

render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle", t5: "done" }, null, 604 * MINUTE);
ready.dismissReady("t5");
render({ t1: "idle", t2: "idle", t3: "idle", t4: "idle", t5: "done" }, null, 605 * MINUTE);
assert.ok(!isReady("t5", "done"), "its check clicked, it isn't ready though Herdr still says done");

// In the sidebar: ready ones under "Ready for review", the rest under "Idle", whatever Herdr says.
const agent = (address, status) => ({ address, pane: "p-" + address, space_name: "s", status, title: address });
const rows = projectRows([], new Set(), {
  agents: [agent("t1", "idle"), agent("t4", "idle"), agent("t5", "done"), agent("t6", "idle")],
  strays: [], shells: [], here: null, placeOf: () => ({ machine: null, tops: [] }),
  ready: { ...ready.savedReady(), t6: { ready: true, lookedSince: null } }, toggledStates: new Set(),
});
const labels = rows.map((r) => r.kind === "state" ? r.label : r.kind === "agent" ? r.agent.address : r.kind);
assert.deepEqual(labels, ["projects", "loose", "Ready for review", "t6", "Idle", "t1", "t4", "t5"]);
console.log("ok herdr-app tree ready");
TEST
node "$scratch/test.mjs"
