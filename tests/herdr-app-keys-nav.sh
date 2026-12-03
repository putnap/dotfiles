#!/usr/bin/env bash
# herdr-app's ctrl+hjkl (mods/keys, "keys.nav-*"): a shell moves to the next pane, and with none
# gets the key typed into it; Neovim gets the key typed, and on another machine the pane moves
# instead when Neovim is at its edge. Runs the mod in node with "herdr" and the gpui modules stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-keys-nav.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, v_flex = element, h_flex = element, InputState = element, Input = element;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
const state = globalThis.herdrState;
const nothing = () => null;
export const machines = () => [], agents = () => [], keys = () => [];
export const spaces = () => state.spaces;
export const panes = () => state.panes;
export const focused = () => state.focused;
export const props = () => ({});
// pane.go moves the focus only when there is a pane that way.
export const run = (name, args) => { state.ran.push([name, args]); if (name === "pane.go" && state.neighbor) state.focused = state.neighbor; };
export const nextCommand = () => new Promise((resolve) => state.waiting.push(resolve));
export const hc = async (args) => { state.ran.push(["hc", args]); return { code: 0, stdout: "{}", stderr: "" }; };
// Neovim's answer to "are you at this edge?", asked on its machine.
export const exec = async (command, args, options) => { if (args.includes("--remote-expr")) state.asked.push(options?.on); return { code: 0, stdout: state.atEdge ? "1" : "0", stderr: "" }; };
export const appHome = () => "/app";
export const theme = () => new Proxy({}, { get: () => "#000000" });
export const readTextFile = async () => null;
export const openOverlay = nothing, closeOverlay = nothing, home = nothing, notify = nothing, shared = nothing, setShared = nothing;
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => stubs[specifier] ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const shell = { space: "local", pane: "p1", terminal: "t1" }, vim = { space: "local", pane: "p2", terminal: "t2" }, labVim = { space: "remote", pane: "p3", terminal: "lab/t3" };
const state = globalThis.herdrState = {
  spaces: [{ id: "local", machine: null }, { id: "remote", machine: "lab" }],
  panes: [{ pane: "p1", program: { key: "zsh" } }, { pane: "p2", program: { key: "nvim" } }, { pane: "p3", program: { key: "nvim" } }],
  focused: shell, neighbor: null, atEdge: false, ran: [], asked: [], waiting: [],
};
const { default: Keys } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/keys/main.js");
const cx = { focus_handle: () => ({ focus() {} }), spawn: (task) => task(cx), notify() {}, stop_propagation() {}, timer: { after() {} } };
const settle = () => new Promise((done) => setTimeout(done, 0));
new Keys().init({}, cx);
const from = async (pane, name) => { state.focused = pane; state.ran.length = 0; state.waiting.shift()(name); await settle(); return state.ran; };
const typed = (keys, terminal) => ["terminal.send_key", { keys, terminal }];

state.neighbor = vim;
assert.deepEqual(await from(shell, "nav-right"), [["pane.go", { direction: "right" }]], "a shell with a pane that way: the pane moves, nothing is typed");
state.neighbor = null;
assert.deepEqual(await from(shell, "nav-left"), [["pane.go", { direction: "left" }], typed("ctrl-h", "t1")], "a shell with none: the key is typed into it");

assert.deepEqual(await from(vim, "nav-down"), [typed("ctrl-j", "t2")], "Neovim here: the key is typed, Neovim moves or calls back at its edge");

assert.deepEqual(await from(labVim, "nav-up"), [typed("ctrl-k", "lab/t3")], "Neovim on the lab, not at its edge: the key is typed");
state.atEdge = true;
assert.deepEqual(await from(labVim, "nav-left"), [["pane.go", { direction: "left" }]], "Neovim on the lab at its edge: the pane moves");
assert.deepEqual(state.asked, ["lab", "lab"], "the edge is asked on the lab");
console.log("PASS herdr-app keys nav");
TEST
node "$scratch/test.mjs"
