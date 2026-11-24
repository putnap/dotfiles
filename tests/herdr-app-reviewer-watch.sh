#!/usr/bin/env bash
# The reviewer (mods/reviewer) watches the repo it shows. herdr shares 64 watched folders across
# every mod, so moving to another repo, or to another machine's checkout, lets go of the old
# watch, and a change re-arms exactly one watch. Node runs the mod with "herdr" and gpui stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
mod=$dotfiles/herdr-app/.config/herdr-app/mods/reviewer
scratch=$(mktemp -d /tmp/herdr-app-reviewer-watch.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, svg = element, v_flex = element, h_flex = element, Input = element, Textarea = element, Scrollbar = element, v_virtual_list = element, Popover = element;
export const InputState = element, TextareaState = element, VirtualListScrollHandle = element;
STUB

cat > "$scratch/herdr.mjs" <<'STUB'
// Each watch is { root, live, resolve }; live until it fires or is cancelled.
export const watches = globalThis.watches = [];
export const watchFolder = (root) => {
  const watch = { root, live: true };
  const pending = new Promise((resolve) => { watch.resolve = (paths) => { watch.live = false; resolve(paths); }; });
  pending.cancel = () => watch.resolve([]);
  watches.push(watch);
  return pending;
};
const nothing = () => null;
export const spaces = nothing, panes = nothing, focused = nothing, exec = nothing, readTextFile = nothing, theme = nothing, settings = nothing, nextCommand = nothing, props = nothing, shared = nothing, setShared = nothing, run = nothing, agents = nothing, knownAgents = nothing, hc = nothing, notify = nothing, closeOverlay = nothing, openOverlay = nothing, window = nothing;
STUB

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => specifier in stubs ? { url: \`file://$scratch/\${stubs[specifier]}\`, shortCircuit: true } : next(specifier, context),
});
const fail = (message) => { console.error("FAIL:", message); process.exit(1); };
const live = () => globalThis.watches.filter((w) => w.live).map((w) => w.root);
const same = (want, what) => { if (JSON.stringify(live()) !== JSON.stringify(want)) fail(\`\${what}: watching \${JSON.stringify(live())}, wanted \${JSON.stringify(want)}\`); };
const settle = () => new Promise((resolve) => setTimeout(resolve, 0));

const { default: Reviewer } = await import("$mod/main.js");
const reviewer = Object.create(Reviewer.prototype);
let refreshes = 0;
reviewer.refresh = () => { refreshes++; };
const cx = { spawn: (task) => task(cx) };

reviewer.watch("/a", cx);
same(["/a"], "first repo");
reviewer.watch("/b", cx);
await settle();
same(["/b"], "after moving to another repo");
if (refreshes !== 0) fail("letting go of /a refreshed the view");

globalThis.watches.find((w) => w.live).resolve(["/b/file"]);
await settle();
same(["/b"], "after a change");
if (refreshes !== 1) fail(\`a change refreshed \${refreshes} times, wanted 1\`);

reviewer.watch("/b", cx);
same(["/b"], "asked again for the same repo");

reviewer.on = "remote";
reviewer.watch("/c", cx);
await settle();
same([], "on another machine's checkout");
console.log("ok: the reviewer holds one watch, on the repo it shows");
TEST

node "$scratch/test.mjs"
