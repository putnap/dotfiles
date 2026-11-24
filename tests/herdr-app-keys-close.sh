#!/usr/bin/env bash
# herdr-app's prefix+x and prefix+D (mods/keys): closing a space's last pane, or the space, asks
# to remove the worktree and its branch when the space is a linked worktree (git-worktree's
# dialog), and closes any other space (or one whose folder is gone) without asking; a pane with others beside it just closes.
# Runs the mod in node with "herdr" and the gpui modules stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-keys-close.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
// Every element call answers the same chainable nothing, but the key handler is kept to press.
const element = new Proxy(function () {}, {
  get: (_target, name) => (name === "on_key_down" ? (handler) => { globalThis.herdrState.onKey = handler; return element; } : element),
  apply: () => element,
});
export class View {}
export const div = element, v_flex = element, h_flex = element, InputState = element, Input = element;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
const state = globalThis.herdrState;
const nothing = () => null;
export const machines = () => state.machines;
export const spaces = () => state.spaces;
export const focused = () => state.focused;
export const props = () => state.props;
export const run = (name, args) => { state.ran.push([name, args]); };
export const openOverlay = (spec) => { state.overlays.push(spec); return "overlay"; };
export const closeOverlay = (id) => { state.closed.push(id); };
export const nextCommand = () => new Promise((resolve) => state.waiting.push(resolve));
export const hc = async (args) => { state.hc.push(args); return { code: 0, stdout: JSON.stringify({ address: "t9" }), stderr: "" }; };
export const exec = async (command, args, options) => (command === "git" ? state.git(options.cwd) : { code: 0, stdout: "1000 800", stderr: "" });
export const appHome = () => "/app";
export const theme = () => new Proxy({}, { get: () => "#000000" });
export const panes = () => state.panes, agents = () => [], keys = () => [];
export const readTextFile = async () => null;
export const home = nothing, notify = nothing, shared = nothing, setShared = nothing;
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => stubs[specifier] ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
// /repo is a main checkout, /repo-eng-1 a worktree of it, /tmp no repo at all.
const gitDirs = { "/repo": "/repo/.git\\n/repo/.git", "/repo-eng-1": "/repo/.git/worktrees/repo-eng-1\\n/repo/.git" };
const state = globalThis.herdrState = {
  machines: [{ name: null, layout: "ready" }],
  spaces: [{ id: "main", machine: null, tabs: [{ id: "t1" }] }, { id: "wt", machine: null, tabs: [{ id: "t2" }] }, { id: "two", machine: null, tabs: [{ id: "t3" }] }],
  panes: [{ pane: "p1", tab: "t1" }, { pane: "p2", tab: "t2" }, { pane: "p3", tab: "t3" }, { pane: "p4", tab: "t3" }],
  git: (cwd) => { if (cwd === "/gone") throw new Error("herdr.exec: cannot start folder /gone"); return gitDirs[cwd] ? { code: 0, stdout: gitDirs[cwd] + "\\n", stderr: "" } : { code: 128, stdout: "", stderr: "not a git repository" }; },
  focused: null, props: {},
  ran: [], overlays: [], closed: [], waiting: [], hc: [], onKey: null,
};
const { default: Keys } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/keys/main.js");
const cx = { focus_handle: () => ({ focus() {} }), spawn: (task) => task(cx), notify() {}, stop_propagation() {}, timer: { after() {} } };
const settle = () => new Promise((done) => setTimeout(done, 0));
new Keys().init({}, cx);
const command = async (name) => { state.waiting.shift()(name); await settle(); };

state.focused = { space: "wt", pane: "p2", cwd: "/repo-eng-1" };
await command("press:x");
assert.deepEqual([state.overlays.at(-1)?.props, state.ran.length], [{ space: "wt", folder: "/repo-eng-1", action: "remove" }, 0], "the last pane of a worktree's space: remove the worktree and its branch?");
state.focused = { space: "main", pane: "p1", cwd: "/repo" };
await command("press:x");
assert.deepEqual(state.ran.at(-1), ["space.close", { id: "main", confirmed: true }], "the last pane of the main checkout's space: closed without asking");
state.focused = { space: "main", pane: "p1", cwd: "/tmp" };
await command("press:D");
assert.deepEqual(state.ran.at(-1), ["space.close", { id: "main", confirmed: true }], "D outside a repo: closed without asking");
state.focused = { space: "wt", pane: "p2", cwd: "/gone" };
await command("press:D");
assert.deepEqual(state.ran.at(-1), ["space.close", { id: "wt", confirmed: true }], "D on a space whose folder was removed: closed without asking");
state.focused = { space: "wt", pane: "p2", cwd: "/repo-eng-1" };
const opened = state.overlays.length;
await command("press:D");
assert.deepEqual([state.overlays.length, state.overlays.at(-1).props.action], [opened + 1, "remove"], "D on a worktree's space: the removal dialog");
state.focused = { space: "two", pane: "p3", cwd: "/repo-eng-1" };
await command("press:x");
assert.deepEqual(state.ran.at(-1), ["pane.close", undefined], "a pane with another beside it just closes");
console.log("PASS herdr-app keys close");
TEST
node "$scratch/test.mjs"
