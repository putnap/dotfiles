#!/usr/bin/env bash
# herdr-app's cmd+n (mods/keys, "keys.new-space"): alone, this computer gets a new space at
# once; with another machine in reach a menu asks where, the focused space's machine lit, and
# enter, a digit or j/k then enter open the space there. ctrl+\ ctrl+g hands the worktree picker
# the focused space's machine and folder, and starts it in a folder only when that is here.
# prefix+i asks gh on the focused space's machine.
# Runs the mod in node with "herdr" and the gpui modules stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-keys-space.XXXXXX)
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
export const exec = async (command, args, options) => { state.execs.push([command, options]); return command === "gh" ? { code: 1, stdout: "", stderr: "" } : { code: 0, stdout: "1000 800", stderr: "" }; };
export const appHome = () => "/app";
export const theme = () => new Proxy({}, { get: () => "#000000" });
export const panes = () => [], agents = () => [], keys = () => [];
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
const here = { name: null, layout: "ready" }, lab = { name: "lab", layout: "ready" }, off = { name: "off", layout: "unavailable" };
const state = globalThis.herdrState = {
  machines: [here, off],
  spaces: [{ id: "local", machine: null }, { id: "remote", machine: "lab" }],
  focused: { space: "local", cwd: "/repo" }, props: {},
  ran: [], overlays: [], closed: [], waiting: [], hc: [], execs: [], onKey: null,
};
const { default: Keys } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/keys/main.js");
const cx = { focus_handle: () => ({ focus() {} }), spawn: (task) => task(cx), notify() {}, stop_propagation() {}, timer: { after() {} } };
const settle = () => new Promise((done) => setTimeout(done, 0));
new Keys().init({}, cx);
const command = async (name) => { state.waiting.shift()(name); await settle(); };

await command("new-space");
assert.deepEqual([state.ran.at(-1), state.overlays.length], [["space.new", undefined], 0], "no other machine in reach: a new space at once");

state.machines = [here, lab, off];
await command("new-space");
assert.deepEqual(state.overlays.at(-1).props, { machines: [null, "lab"], lit: 0 }, "another machine: the menu, this computer lit");
state.focused = { space: "remote", cwd: "/lab/repo" };
await command("press:N");
assert.deepEqual(state.overlays.at(-1).props, { machines: [null, "lab"], lit: 1 }, "from a space on the lab: the lab lit");

// The menu itself: the copy the overlay opens with those props.
const menu = (props) => { state.props = { overlay: "menu", ...props }; const view = new Keys(); view.init({}, cx); view.render(); return view; };
const press = (key) => state.onKey({ key, keystroke: key }, cx);
menu({ machines: [null, "lab"], lit: 1 });
press("enter");
assert.deepEqual([state.ran.at(-1), state.closed.at(-1)], [["space.new", { machine: "lab" }], "menu"], "enter: the lit machine, and the menu closes");
menu({ machines: [null, "lab"], lit: 1 });
press("1");
assert.deepEqual(state.ran.at(-1), ["space.new", { machine: "" }], "1: this computer");
const stepped = menu({ machines: [null, "lab"], lit: 0 });
press("j");
stepped.render();
press("enter");
assert.deepEqual(state.ran.at(-1), ["space.new", { machine: "lab" }], "j then enter: the next machine");
state.props = {};

// The worktree picker: told where you are; started in your folder only when that is here.
await command("press:ctrl-g");
assert.deepEqual(state.hc.at(-1), ["run", "--bg", "--json", "--", "bash", "/app/mods/git-worktree/pick.sh", "lab", "/lab/repo"], "from the lab: its machine and folder, no folder to start in");
state.focused = { space: "local", cwd: "/repo" };
await command("press:ctrl-g");
assert.deepEqual(state.hc.at(-1), ["run", "--bg", "--json", "--cwd", "/repo", "--", "bash", "/app/mods/git-worktree/pick.sh", "", "/repo"], "from here: started in the folder");

// lazygit runs where the focused terminal is: on the lab in its folder, here in yours. On the lab
// through its login zsh: herdr-core's own PATH there lacks the tools a shell finds.
state.focused = { space: "remote", cwd: "/lab/repo" };
await command("press:g");
assert.deepEqual(state.hc.at(-1), ["run", "--bg", "--json", "--on", "lab", "--cwd", "/lab/repo", "--", "zsh", "-lic", 'exec "\$@"', "zsh", "lazygit"], "from the lab: on the lab, in its folder, through its shell");
state.focused = { space: "local", cwd: "/repo" };
await command("lazygit");
assert.deepEqual(state.hc.at(-1), ["run", "--bg", "--json", "--cwd", "/repo", "--", "lazygit"], "from here: here, in the folder");
assert.ok(!state.ran.some(([name]) => name === "pane.focus"), "a popup takes the keyboard itself: pane.focus can't reach it");
// prefix+i asks gh where the focused terminal is: a lab space's pull request on the lab.
state.focused = { space: "remote", cwd: "/lab/repo" };
await command("press:i");
assert.deepEqual(state.execs.find(([c]) => c === "gh"), ["gh", { cwd: "/lab/repo", on: "lab" }], "prefix+i from the lab: gh runs on the lab, in its folder");
console.log("PASS herdr-app keys new space");
TEST
node "$scratch/test.mjs"
