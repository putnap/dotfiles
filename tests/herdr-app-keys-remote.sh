#!/usr/bin/env bash
# herdr-app's prefix keys (mods/keys) on a space on another machine: renaming (<) and forking (f)
# the Claude session read its session file and transcript there, and hunk (r) finds its base
# there too, since the terminal's process and folder are on that machine, not this computer.
# Runs the mod in node with "herdr" and the gpui modules stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-keys-remote.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, v_flex = element, h_flex = element, InputState = element, Input = element;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
const state = globalThis.herdrState;
const nothing = () => null;
export const machines = () => [{ name: null, layout: "ready" }, { name: "lab", layout: "ready" }];
export const spaces = () => [{ id: "lab/s1", machine: "lab", tabs: [{ id: "lab/t1" }] }];
export const focused = () => ({ space: "lab/s1", tab: "lab/t1", pane: "lab/p1", terminal: "lab/t7", cwd: "/home/me/app" });
export const props = () => ({});
export const run = (name, args) => { state.ran.push([name, args]); };
export const openOverlay = (spec) => { state.overlays.push(spec); return "overlay"; };
export const closeOverlay = nothing;
export const nextCommand = () => new Promise((resolve) => state.waiting.push(resolve));
export const hc = async (args) => (args[0] === "get" ? { code: 0, stdout: JSON.stringify({ foreground: { pid: 42 } }), stderr: "" } : { code: 0, stdout: "", stderr: "" });
// Only the lab has the session, its transcript and the checkout.
export const exec = async (command, args, options = {}) => {
  if (options.on !== "lab") return { code: 1, stdout: "", stderr: "not here" };
  const script = args[1] ?? "";
  if (script.includes("sessions/")) return { code: 0, stdout: JSON.stringify({ sessionId: "abc", cwd: "/home/me/app", name: "old" }), stderr: "" };
  if (script.includes("permissionMode")) return { code: 0, stdout: '"permissionMode":"plan"\n', stderr: "" };
  if (script.includes("merge-base")) return { code: 0, stdout: "base1\n", stderr: "" };
  return { code: 1, stdout: "", stderr: "" };
};
export const appHome = () => "/app", home = () => "/Users/me";
export const theme = () => new Proxy({}, { get: () => "#000000" });
export const panes = () => [{ pane: "lab/p1", tab: "lab/t1" }], agents = () => [], keys = () => [];
export const readTextFile = async () => null;
export const notify = (n) => { state.notified.push(n); }, shared = nothing, setShared = nothing;
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => stubs[specifier] ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const state = globalThis.herdrState = { ran: [], overlays: [], notified: [], waiting: [] };
const { default: Keys } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/keys/main.js");
const cx = { focus_handle: () => ({ focus() {} }), spawn: (task) => task(cx), notify() {}, timer: { after() {} } };
const settle = () => new Promise((done) => setTimeout(done, 0));
new Keys().init({}, cx);
const command = async (name) => { state.waiting.shift()(name); await settle(); await settle(); };

await command("press:<");
assert.deepEqual([state.notified, state.overlays.at(-1)?.props], [[], { terminal: "lab/t7", name: "old" }], "< on the lab: its session is renamed");
await command("press:f");
assert.deepEqual(state.ran.at(-1), ["terminal.open", { argv: ["zsh", "-lic", 'exec "\$@"', "zsh", "claude", "--resume", "abc", "--fork-session", "--permission-mode", "plan"], folder: "/home/me/app", place: "right" }],
  "f on the lab: its session forked in its mode, through the lab's login zsh for its PATH");
await command("press:r");
assert.deepEqual(state.ran.at(-1), ["pane.split", { direction: "right", argv: ["hunk", "diff", "--watch", "--transparent-bg", "--agent-notes", "base1"] }], "r on the lab: hunk against the base found there");
console.log("PASS herdr-app keys remote");
TEST
node "$scratch/test.mjs"
