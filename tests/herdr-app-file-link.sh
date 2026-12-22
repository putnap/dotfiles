#!/usr/bin/env bash
# herdr-app's link handler (mods/open-in-nvim/link.js): cmd+click on a file path opens it in the
# Neovim running in the same tab, at its line, on this Mac and on another machine alike; a tab
# without Neovim gets one floating over it, to glance at. Herdr gives no path for another
# machine's link, so the clicked text is read from its terminal's folder.
# Runs link.js in node with "herdr" stubbed; the machine is a second home folder, Neovim is real.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(cd "$(mktemp -d /tmp/herdr-app-file-link.XXXXXX)" && pwd -P)
cleanup() {
  kill $(jobs -p) 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$scratch"
}
trap cleanup EXIT

mkdir -p "$scratch/mac/proj" "$scratch/box/repo/src" "$scratch/mac/.local/state/nvim/hc" "$scratch/box/.local/state/nvim/hc"
printf 'one\ntwo\nthree\n' > "$scratch/mac/proj/a.txt"
printf 'one\ntwo\nthree\n' > "$scratch/box/repo/src/app.js"
cp "$scratch/box/repo/src/app.js" "$scratch/box/repo/src/other.js"

mac_socket=$scratch/mac/.local/state/nvim/hc/t-mac.sock
box_socket=$scratch/box/.local/state/nvim/hc/t-box.sock
nvim --headless --clean --listen "$mac_socket" >/dev/null 2>&1 &
nvim --headless --clean --listen "$box_socket" >/dev/null 2>&1 &
for ((i = 0; i < 100; i++)); do
  [[ -S $mac_socket && -S $box_socket ]] && break
  sleep 0.05
done

cat > "$scratch/herdr.mjs" <<STUB
import { spawnSync } from "node:child_process";
export const focused = [];
export const peeks = [];
export const started = [];
export const home = () => "$scratch/mac";
export const panes = () => [
  { tab: "tab-mac", pane: "p-mac", terminal: "t-mac", program: { key: "nvim" } },
  { tab: "tab-box", pane: "p-box", terminal: "t-box", program: { key: "nvim" } },
];
// Herdr learns of the terminal hc started on its third look.
let looks = 0;
export const terminals = () => (++looks > 2 ? [{ address: "t9" }] : []);
export const run = (name, args) => {
  if (name === "pane.focus") focused.push(args.pane);
};
export const openOverlay = ({ layout }) => {
  const shown = layout.children.map(({ content }) => (content.mod ?? "terminal") + " " + (content.terminal ?? content.props.terminal));
  peeks.push(looks > 2 ? shown : "before Herdr knew it");
};
export const notify = () => {};
export const hc = async (args) => {
  if (args[0] !== "run") return { code: 0, stdout: '{"machines":[]}', stderr: "" };
  started.push(args);
  return { code: 0, stdout: '{"address":"t9"}', stderr: "" };
};
// Machine devbox is the home folder box/.
export const exec = async (command, args, options = {}) => {
  const HOME = options.on === "devbox" ? "$scratch/box" : "$scratch/mac";
  const r = spawnSync(command, args, { cwd: options.cwd, env: { ...process.env, HOME }, encoding: "utf8" });
  return { code: r.status, stdout: r.stdout, stderr: r.stderr };
};
STUB

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import { execFileSync } from "node:child_process";
import assert from "node:assert/strict";
registerHooks({ resolve: (s, c, n) => s === "herdr" ? { url: "file://$scratch/herdr.mjs", shortCircuit: true } : n(s, c) });
const { handleLink } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/open-in-nvim/link.js");
const { focused, peeks, started } = await import("herdr");
const onBox = (raw) => handleLink({ link: { kind: "file", raw, path: null }, source: { machine: "devbox", cwd: "$scratch/box/repo", tab: "tab-box", terminal: "t-other" } });
const shown = (socket) => execFileSync("nvim", ["--server", socket, "--remote-expr", "expand('%:p') .. ':' .. line('.')"], { encoding: "utf8" });

assert.equal(await onBox("src/app.js:3"), "handled");
assert.equal(shown("$box_socket"), "$scratch/box/repo/src/app.js:3", "a path from the terminal's folder opens at its line");
assert.equal(focused.at(-1), "p-box", "the Neovim pane is focused");

assert.equal(await onBox("$scratch/box/repo/src/other.js:2."), "handled");
assert.equal(shown("$box_socket"), "$scratch/box/repo/src/other.js:2", "a full path, without the sentence's full stop");

assert.equal(await onBox("src/none.js:1"), "pass", "a path the machine lacks is left to the app");

const local = await handleLink({ link: { kind: "file", raw: "proj/a.txt:2", path: "$scratch/mac/proj/a.txt" }, source: { machine: null, cwd: "$scratch/mac", tab: "tab-mac", terminal: "t-other" } });
assert.equal(local, "handled");
assert.equal(shown("$mac_socket"), "$scratch/mac/proj/a.txt:2", "this Mac's path opens in its own Neovim");

const glance = ["+nnoremap <buffer> q <cmd>qa<cr>"];
const bare = await handleLink({ link: { kind: "file", raw: "proj/a.txt:2:4", path: "$scratch/mac/proj/a.txt" }, source: { machine: null, cwd: "$scratch/mac", tab: "tab-bare", terminal: "t-agent" } });
assert.equal(bare, "handled");
assert.deepEqual(started.at(-1), ["run", "--bg", "--json", "--no-parent", "--rm", "--", "nvim", "+call cursor(2, 4)", ...glance, "$scratch/mac/proj/a.txt"], "a tab without Neovim starts one at the line, q to close");
assert.deepEqual(peeks, [["popup t9", "peek t9", "terminal t9"]], "it floats over the tab, once Herdr knows its terminal, and ends when dismissed");

const bareBox = await handleLink({ link: { kind: "file", raw: "src/app.js:3", path: null }, source: { machine: "devbox", cwd: "$scratch/box/repo", tab: "tab-bare", terminal: "t-agent" } });
assert.equal(bareBox, "handled");
assert.deepEqual(started.at(-1), ["run", "--bg", "--json", "--no-parent", "--rm", "--on", "devbox", "--", "nvim", "+call cursor(3, 1)", ...glance, "$scratch/box/repo/src/app.js"], "another machine's file floats from that machine");
console.log("ok herdr-app file link");
TEST
node "$scratch/test.mjs"
