#!/usr/bin/env bash
# herdr-app's past sessions (mods/atuin-threads) with a space on another machine shown: the
# space's repo is found there, and a thread resumes in a new tab there, in the folder it worked
# in, since that folder is on that machine, not this computer.
# Runs the mod in node with "herdr" and the gpui modules stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-atuin-threads-remote.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, svg = element, image = element, v_flex = element, h_flex = element;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
const state = globalThis.herdrState;
const THREAD = { atuin_id: "th1", title: "fix it", cwd: "/home/me/app/sub", harness: "claude-code", updated_at: "2026-11-20T10:00:00Z", message_count: 3 };
export const spaces = () => [{ id: "lab/s1", machine: "lab", active: true, folder: "/home/me/app/sub", tabs: [] }];
export const panes = () => [];
export const run = (name, args) => { state.ran.push([name, args]); };
export const theme = () => new Proxy({}, { get: () => "#000000" });
export const appHome = () => "/app";
export const window = () => null;
export const readTextFile = async () => null;
// Only the lab has the checkout; this computer's atuin lists every machine's threads.
export const exec = async (command, args, options = {}) => {
  if (command === "atuin") return { code: 0, stdout: JSON.stringify([{ session: THREAD }]), stderr: "" };
  const there = options.on === "lab";
  if (command === "git") return there ? { code: 0, stdout: "/home/me/app\n", stderr: "" } : { code: 128, stdout: "", stderr: "not a git repository" };
  if (command === "test") return { code: there ? 0 : 1, stdout: "", stderr: "" };
  return { code: 1, stdout: "", stderr: "" };
};
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => stubs[specifier] ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const state = globalThis.herdrState = { ran: [] };
const { default: Threads } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/atuin-threads/main.js");
const cx = { spawn: (task) => task(cx), notify() {}, timer: { every() {} } };
const settle = () => new Promise((done) => setTimeout(done, 0));
const view = new Threads();
view.init({}, cx);
await settle();
view.render(cx);
await settle();
assert.equal(view.root("/home/me/app/sub", "lab", cx), "/home/me/app", "the lab space's repo is found on the lab");
view.resume(view.threads[0], false, cx);
await settle();
assert.deepEqual(state.ran.at(-1), ["tab.new", { space: "lab/s1", name: "fix it", folder: "/home/me/app/sub", argv: ["atuin", "threads", "resume", "th1"] }], "the thread resumes on the lab, in its folder");
console.log("PASS herdr-app atuin threads remote");
TEST
node "$scratch/test.mjs"
