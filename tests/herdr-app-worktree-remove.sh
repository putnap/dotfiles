#!/usr/bin/env bash
# herdr-app's worktree removal dialog (mods/git-worktree, action "remove") on a real repo whose
# pull request merged and whose remote branch GitHub already deleted: Enter closes the dialog at
# once, then the space closes, its programs stop, the worktree and its branch go (the remote
# branch being gone already is no error), and a toast says it is done. A locked worktree is refused,
# unless a Claude session locked it: its lock is released once that session's process is gone.
# Runs the mod in node with "herdr" and the gpui modules stubbed; git runs for real, gh answers MERGED.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-worktree-remove.XXXXXX)
# Resolved, because git reports /tmp checkouts by their real /private/tmp path.
scratch=$(cd "$scratch" && pwd -P)
trap 'rm -rf "$scratch"' EXIT

git init -q -b main "$scratch/origin"
git -C "$scratch/origin" -c user.name=t -c user.email=t@e commit -q --allow-empty -m init
git clone -q "$scratch/origin" "$scratch/app"
git -C "$scratch/app" worktree add -q -b feat "$scratch/app-feat"
git -C "$scratch/app-feat" push -q -u origin feat 2>/dev/null
git -C "$scratch/origin" branch -q -D feat # GitHub deleting the merged pull request's branch
git -C "$scratch/app" worktree add -q -b kept "$scratch/app-kept"
git -C "$scratch/app" worktree lock --reason "on a USB disk" "$scratch/app-kept"
ended_pid=$(sh -c 'echo $$')
git -C "$scratch/app" worktree add -q -b ended "$scratch/app-ended"
git -C "$scratch/app" worktree lock --reason "claude session ended (pid $ended_pid start 1)" "$scratch/app-ended"
git -C "$scratch/app" worktree add -q -b busy "$scratch/app-busy"
git -C "$scratch/app" worktree lock --reason "claude session busy (pid $$ start 1)" "$scratch/app-busy"

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, svg = element, v_flex = element, h_flex = element, InputState = element, Input = element, Scrollbar = element;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
import { execFile } from "node:child_process";
const state = globalThis.herdrState;
export const props = () => state.props;
export const spaces = () => state.spaces;
export const panes = () => state.panes, terminals = () => state.terminals, agents = () => [];
export const run = (name, args) => { state.events.push([name, args]); };
export const closeOverlay = (id) => { state.events.push(["closeOverlay", id]); };
export const notify = (n) => { state.events.push(["notify", n]); };
export const theme = () => new Proxy({}, { get: () => "#000000" });
export const home = () => state.home, checking = () => false;
export const exec = (command, args, options = {}) => {
  if (command === "gh") return Promise.resolve({ code: 0, stdout: JSON.stringify({ number: 7, url: "https://x/7", state: "MERGED" }), stderr: "" });
  return new Promise((resolve) => execFile(command, args, { cwd: options.cwd, env: { ...process.env, XDG_STATE_HOME: state.home } }, (error, stdout, stderr) => resolve({ code: error ? error.code ?? 1 : 0, stdout, stderr })));
};
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import { existsSync } from "node:fs";
import { execFileSync } from "node:child_process";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => stubs[specifier] ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const state = globalThis.herdrState = {
  props: { space: "s1", action: "remove", overlay: "o1" },
  spaces: [
    { id: "s1", machine: null, folder: "$scratch/app-feat", tabs: [{ id: "tab1" }] },
    { id: "s2", machine: null, folder: "$scratch/app-kept", tabs: [] },
    { id: "s3", machine: null, folder: "$scratch/app-ended", tabs: [] },
    { id: "s4", machine: null, folder: "$scratch/app-busy", tabs: [] },
  ],
  panes: [{ tab: "tab1", terminal: "t1", cwd: "$scratch/app-feat" }],
  terminals: [{ address: "t1", state: "live" }],
  home: "$scratch",
  events: [],
};
const { default: Worktree } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/git-worktree/main.js");
const spawned = [];
const cx = { sleep: (ms) => new Promise((r) => setTimeout(r, ms)), focus_handle: () => ({ focus() {} }), timer: { after() {} }, notify() {}, stop_propagation() {}, spawn: (task, options) => { spawned.push(options); setTimeout(() => task(cx), 0); } };
const until = async (done, what) => { for (let i = 0; i < 400 && !done(); i++) await new Promise((r) => setTimeout(r, 10)); assert.ok(done(), what); };

state.props = { space: "s2", action: "remove", overlay: "o2" };
const lockedView = new Worktree();
lockedView.init(state.props, cx);
await until(() => lockedView.repo !== undefined, "the dialog reads the locked repo");
lockedView.key({ key: "enter" }, cx);
await until(() => lockedView.error !== "", "a locked worktree is refused");
assert.equal(lockedView.error, "This worktree is locked: on a USB disk");
assert.deepEqual(state.events, [], "a locked worktree closes nothing");
assert.equal(existsSync("$scratch/app-kept"), true, "the locked worktree stays");

state.props = { space: "s1", action: "remove", overlay: "o1" };
const view = new Worktree();
view.init(state.props, cx);
await until(() => view.repo !== undefined, "the dialog reads the repo");
assert.equal(view.error, "", "the dialog opens without an error");
view.key({ key: "enter" }, cx);
await until(() => state.events.some(([name]) => name === "space.close"), "the space closes");
await new Promise((r) => setTimeout(r, 200));
assert.equal(existsSync("$scratch/app-feat"), true, "the folder stays while the space's programs still run");
state.terminals = [{ address: "t1", state: "exited" }];
await until(() => state.events.some(([name]) => name === "notify"), "a toast once it is done");
const names = state.events.map(([name]) => name);
assert.deepEqual(names, ["closeOverlay", "space.close", "notify"], "the dialog closes first, then the space, then the toast");
assert.deepEqual(spawned.at(-1), { owner: null }, "the removal outlives the dialog");
assert.deepEqual(state.events.at(-1)[1], { title: "Worktree deleted", body: "feat", level: "success" }, "the toast says it is done, though the remote branch was gone already");
assert.equal(existsSync("$scratch/app-feat"), false, "the worktree's folder is gone");
assert.equal(execFileSync("git", ["-C", "$scratch/app", "branch", "--list", "feat"], { encoding: "utf8" }), "", "the branch is gone");

// Deletes the worktree of space \`id\` and answers the toast it ends with.
const removeSpace = async (id) => {
  state.events = [];
  state.props = { space: id, action: "remove", overlay: "o-" + id };
  const claudeView = new Worktree();
  claudeView.init(state.props, cx);
  await until(() => claudeView.repo !== undefined, "the dialog reads the repo");
  claudeView.key({ key: "enter" }, cx);
  await until(() => state.events.some(([name]) => name === "notify"), "a toast once it is done");
  return state.events.at(-1)[1];
};
assert.equal((await removeSpace("s3")).title, "Worktree deleted", "an ended Claude session's lock is released");
assert.equal(existsSync("$scratch/app-ended"), false, "the ended session's worktree is gone");
assert.deepEqual(await removeSpace("s4"), { title: "Worktree not deleted", body: "A Claude session elsewhere still uses this worktree (pid $$).", level: "error" });
assert.equal(existsSync("$scratch/app-busy"), true, "a running Claude session's worktree stays");
console.log("PASS herdr-app worktree remove");
TEST
node "$scratch/test.mjs"
