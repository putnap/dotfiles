#!/usr/bin/env bash
# The tab bar (mods/tab-bar) steps tabs on a scroll as herdr's shipped bar does: a trackpad flick,
# dozens of small events, moves one tab, not one per event; a mouse notch moves one; a long swipe
# keeps going a tab at a time. Node runs the mod with "herdr" and gpui stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
mod=$dotfiles/herdr-app/.config/herdr-app/mods/tab-bar
scratch=$(mktemp -d /tmp/herdr-app-tab-bar-scroll.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, svg = element, image = element, h_flex = element;
STUB

cat > "$scratch/herdr.mjs" <<'STUB'
export const ran = globalThis.ran = [];
export const run = (command) => { ran.push(command); return null; };
const nothing = () => null;
export const spaces = nothing, panes = nothing, openOverlay = nothing, theme = nothing, window = nothing, shared = nothing, layout = nothing, settings = nothing, keys = nothing;
STUB

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => specifier in stubs ? { url: \`file://$scratch/\${stubs[specifier]}\`, shortCircuit: true } : next(specifier, context),
});
globalThis.localStorage = { getItem: () => null, setItem: () => {} };
const fail = (message) => { console.error("FAIL:", message); process.exit(1); };
const steps = (want, what) => { if (globalThis.ran.length !== want) fail(\`\${what}: \${globalThis.ran.length} tab steps (\${globalThis.ran}), wanted \${want}\`); globalThis.ran.length = 0; };
const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const { default: TabBar } = await import("$mod/main.js");
const bar = new TabBar();
bar.init();
const wheel = (event) => bar.wheel({ touch_phase: "moved", ...event });

// A flick: 30 events of 4px within a few milliseconds, as a macOS trackpad sends them.
wheel({ touch_phase: "started", delta: { x: 0, y: 4 } });
for (let i = 0; i < 29; i++) wheel({ delta: { x: 0, y: 4 } });
steps(1, "a trackpad flick");

await pause(300);
wheel({ delta: { x: 0, y: -3 }, delta_lines: { x: 0, y: -1 } });
steps(1, "one mouse wheel notch");

await pause(300);
for (let i = 0; i < 4; i++) { wheel({ delta: { x: 0, y: 70 } }); await pause(120); }
steps(4, "a long, slow swipe");
console.log("ok: the tab bar steps one tab per flick or notch");
TEST

node "$scratch/test.mjs"
