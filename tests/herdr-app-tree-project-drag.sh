#!/usr/bin/env bash
# Dragging a chat in herdr-app's tree (mods/tree/main.js): released inside a project, only the
# chat pressed moves there; on "No project", out of its project. Where it lands is
# read from the release: a project passed over on the way, a release outside every project, back
# in its own project, and a press that barely moved move nothing.
# Runs the mod in node with "herdr" and the gpui modules stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-tree-project-drag.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, svg = element, v_flex = element, h_flex = element, Input = element, InputState = element;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
const nothing = () => null;
const store = {};
export const shared = (key) => store[key] ?? null;
export const setShared = (key, value) => { store[key] = JSON.parse(JSON.stringify(value)); };
export const panes = () => [];
export const hc = async () => ({ code: 1, stdout: "", stderr: "" });
export const window = nothing, run = nothing, spaces = () => [], focused = nothing, theme = nothing, nextCommand = nothing, setAgentOrder = nothing, keys = nothing, agents = () => [], terminals = () => [], openOverlay = nothing, notify = nothing, checking = nothing, machines = nothing, exec = nothing, home = nothing, readTextFile = nothing, appHome = nothing, props = nothing, closeOverlay = nothing;
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => specifier in stubs ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const { default: Tree } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/main.js");
const projects = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/projects.js");
const chat = (id) => ({ id, title: id, machine: null, folder: "/p", address: null, session: "s-" + id });
const start = () => projects.saveProjects([{ id: "a", name: "A", chats: [chat("one"), chat("two")] }, { id: "b", name: "B", chats: [] }]);
const chatsIn = () => projects.savedProjects().map((p) => p.chats.map((c) => c.id));
const cx = { notify: () => {} };
const zoneA = { x: 0, y: 0, width: 280, height: 100 }, zoneB = { x: 0, y: 100, width: 280, height: 40 }, strip = { x: 0, y: 150, width: 280, height: 32 };
const at = (x, y) => ({ position: { x, y }, local_position: { x, y }, pressed_button: "left" });

// Drags "two" from A over the zones on the way, released at release.
function drag(zones, release, moves = [at(20, 80), at(20, 120)]) {
  const tree = Object.create(Tree.prototype);
  tree.press({ key: "chat:two", kind: "chat", chat: chat("two"), projectId: "a" }, at(20, 60));
  for (const move of moves) tree.dragOver(move, cx);
  for (const [zone, bounds] of zones) tree.overZone(zone, bounds, cx);
  tree.drop(at(release.x, release.y), cx);
}

start();
drag([["a", zoneA], ["b", zoneB]], { x: 20, y: 120 });
assert.deepEqual(chatsIn(), [["one"], ["two"]], "released inside B, only the chat pressed moves there");

start();
drag([["b", zoneB], ["a", zoneA]], { x: 20, y: 300 });
assert.deepEqual(chatsIn(), [["one", "two"], []], "a project passed over on the way, released outside every project, moves nothing");

start();
drag([["b", zoneB], ["a", zoneA]], { x: 20, y: 50 });
assert.deepEqual(chatsIn(), [["one", "two"], []], "back in its own project, nothing moves");

start();
drag([["out", strip]], { x: 20, y: 160 });
assert.deepEqual(chatsIn(), [["one"], []], "on No project, out of its project");

start();
drag([["b", zoneB]], { x: 21, y: 62 }, [at(21, 62)]);
assert.deepEqual(chatsIn(), [["one", "two"], []], "a press that barely moved is a click, not a drag");
console.log("ok herdr-app tree project drag");
TEST
node "$scratch/test.mjs"
