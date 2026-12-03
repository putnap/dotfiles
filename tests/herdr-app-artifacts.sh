#!/usr/bin/env bash
# herdr-app's tree copies each ssh machine's ~/artifacts into this Mac's every minute: a new page
# arrives with a toast whose click opens it, a page this Mac has newer stays, and a machine reached
# only through herdr-core (no ssh) or out of reach is left alone. Runs artifacts.js in node with "herdr" stubbed and real rsync,
# with the machine's home a local folder.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-artifacts.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

mkdir -p "$scratch/box/artifacts/js" "$scratch/mac/artifacts/js"
echo "box page" > "$scratch/box/artifacts/js/2030-01-02-plan.html"
echo "box old" > "$scratch/box/artifacts/js/2030-01-01-notes.html"
touch -t 202001010000 "$scratch/box/artifacts/js/2030-01-01-notes.html"
echo "mac newer" > "$scratch/mac/artifacts/js/2030-01-01-notes.html"

cat > "$scratch/herdr.mjs" <<STUB
import { spawnSync } from "node:child_process";
export const calls = [], notices = [], opened = [];
export const notify = (notice) => { notices.push(notice); };
export const home = () => "$scratch/mac";
export const machines = () => [{ name: "devbox" }, { name: "lab" }, { name: "gone" }];
export const hc = async () => ({ code: 0, stderr: "", stdout: JSON.stringify({ machines: [
  { name: "devbox", target: "devbox", via: false }, { name: "lab", target: "fly ssh", via: true }, { name: "gone", target: "gone", via: false }] }) });
// ssh destinations: devbox is the local folder box/, gone is out of reach.
export const exec = async (command, args) => {
  if (command === "open") { opened.push(args[0]); return { code: 0, stdout: "", stderr: "" }; }
  calls.push([command, ...args].join(" "));
  if (args.some((a) => a.startsWith("gone:"))) throw new Error("unreachable");
  const r = spawnSync(command, args.map((a) => a.replace(/^devbox:/, "$scratch/box/")), { encoding: "utf8" });
  return { code: r.status, stdout: r.stdout, stderr: r.stderr };
};
STUB
printf 'export const div = () => ({});\nexport const h_flex = () => ({});\nexport const v_flex = () => ({});\n' > "$scratch/gpui.mjs"

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({ resolve: (s, c, n) => stubs[s] ? { url: "file://$scratch/" + stubs[s], shortCircuit: true } : n(s, c) });
const { pullArtifacts, openNewestPage } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/artifacts.js");
const { calls, notices, opened } = await import("herdr");
await pullArtifacts();
const page = (name) => readFileSync("$scratch/mac/artifacts/js/" + name, "utf8").trim();
assert.equal(page("2030-01-02-plan.html"), "box page", "a new page arrives");
assert.equal(page("2030-01-01-notes.html"), "mac newer", "a page this Mac has newer stays");
assert.deepEqual(calls.map((c) => c.split(" ").at(-2)), ["devbox:artifacts/", "gone:artifacts/"], "only ssh machines are pulled");
assert.deepEqual(notices.map((n) => [n.title, n.body, n.action.name]), [["New page from devbox", "js/2030-01-02-plan.html. Click to open.", "tree.open-page"]], "the arrival is one toast");
openNewestPage();
assert.deepEqual(opened, ["$scratch/mac/artifacts/js/2030-01-02-plan.html"], "a click on it opens the page");
await pullArtifacts();
assert.equal(notices.length, 1, "nothing new the next minute: no toast");
console.log("ok herdr-app artifacts");
TEST
node "$scratch/test.mjs"
