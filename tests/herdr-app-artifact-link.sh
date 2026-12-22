#!/usr/bin/env bash
# herdr-app's link handler (mods/open-in-nvim/link.js): cmd+click on a ~/artifacts page in another
# machine's terminal opens this Mac's copy; a page not here yet is fetched over ssh first; a page
# the machine doesn't have is an error notice; a click in this Mac's terminal is left to the app.
# Runs link.js in node with "herdr" stubbed and real rsync, the machine's home a local folder.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-artifact-link.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

mkdir -p "$scratch/box/artifacts/js" "$scratch/mac/artifacts/js"
echo "synced" > "$scratch/mac/artifacts/js/synced.html"
echo "fresh" > "$scratch/box/artifacts/js/fresh.html"

cat > "$scratch/herdr.mjs" <<STUB
import { spawnSync } from "node:child_process";
export const opened = [], notices = [], copies = [];
export const home = () => "$scratch/mac";
export const panes = () => [];
export const terminals = () => [];
export const run = () => {};
export const openOverlay = () => {};
export const notify = (notice) => { notices.push(notice.title); };
export const hc = async () => ({ code: 0, stderr: "", stdout: JSON.stringify({ machines: [
  { name: "devbox", target: "devbox", via: false }, { name: "lab", target: "fly ssh", via: true }] }) });
// ssh destination devbox is the local folder box/; open only records.
export const exec = async (command, args) => {
  if (command === "open") { opened.push(args[0]); return { code: 0, stdout: "", stderr: "" }; }
  if (command === "rsync") copies.push(args.at(-2));
  const r = spawnSync(command, args.map((a) => a.replace(/^devbox:/, "$scratch/box/")), { encoding: "utf8" });
  return { code: r.status, stdout: r.stdout, stderr: r.stderr };
};
STUB

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
registerHooks({ resolve: (s, c, n) => s === "herdr" ? { url: "file://$scratch/herdr.mjs", shortCircuit: true } : n(s, c) });
const { handleLink } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/open-in-nvim/link.js");
const { opened, notices, copies } = await import("herdr");
const click = (raw, machine) => handleLink({ link: { kind: "file", raw, path: null }, source: { machine, tab: "t", terminal: "t1" } });
const mac = "$scratch/mac/artifacts/js/";

assert.equal(await click("~/artifacts/js/synced.html", "devbox"), "handled");
assert.deepEqual([opened.at(-1), copies.length], [mac + "synced.html", 0], "a page already here opens at once");

assert.equal(await click("/home/someone/artifacts/js/fresh.html", "devbox"), "handled");
assert.deepEqual([opened.at(-1), copies.at(-1)], [mac + "fresh.html", "devbox:artifacts/js/fresh.html"], "a page not here yet is fetched, then opens");
assert.equal(readFileSync(mac + "fresh.html", "utf8").trim(), "fresh");

assert.equal(await click("~/artifacts/js/synced.html.", "devbox"), "handled");
assert.equal(opened.at(-1), mac + "synced.html", "the sentence's full stop after the path is dropped");
opened.pop();

assert.equal(await click("~/artifacts/js/none.html", "devbox"), "handled");
assert.deepEqual([opened.length, notices.at(-1)], [2, "Page not found"], "a page the machine lacks: a notice, nothing opens");

assert.equal(await click("~/artifacts/js/fresh2.html", "lab"), "handled");
assert.deepEqual([opened.length, copies.length], [2, 2], "a machine without ssh: nothing to copy over");

assert.equal(await click("~/artifacts/js/synced.html", null), "pass", "this Mac's terminal: the app's usual opener");
assert.equal(await click("~/code/artifacts/readme.md", "devbox"), "pass", "another folder named artifacts isn't a page");
assert.equal(opened.length, 2);
console.log("ok herdr-app artifact link");
TEST
node "$scratch/test.mjs"
