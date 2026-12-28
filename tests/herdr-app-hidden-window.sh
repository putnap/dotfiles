#!/usr/bin/env bash
# Mod timers keep running while herdr-app's window is hidden (0.1.18). The tree's polls (git, gh,
# accounts, reviews) skip a tick while the window isn't shown and run once it is; the atuin sync
# check runs either way, as it restores a rebooted machine's key, and so does the gcloud one, as a
# sign-in that ran out is a toast. What chats ask to run elsewhere is followed too: they wait for it.
# Runs the mod in node with "herdr" and the gpui modules stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-hidden-window.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export class View {}
export const div = element, svg = element, v_flex = element, h_flex = element, Input = element, InputState = element;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
const nothing = () => null;
export const window = () => globalThis.shownWindow;
export const run = nothing, spaces = nothing, panes = nothing, focused = nothing, theme = nothing, nextCommand = nothing, setAgentOrder = nothing, keys = nothing, agents = nothing, terminals = nothing, openOverlay = nothing, notify = nothing, checking = nothing, machines = nothing, shared = nothing, setShared = nothing, exec = nothing, hc = nothing, home = nothing, readTextFile = nothing, appHome = nothing, props = nothing, closeOverlay = nothing;
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => specifier in stubs ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const { default: Tree } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/main.js");
const tree = Object.create(Tree.prototype);
let polls = 0, atuinChecks = 0, gcloudChecks = 0, askedLooks = 0;
for (const name of ["refreshGit", "refreshEachMinute", "refreshAccounts", "refreshReviews"]) tree[name] = () => { polls++; };
tree.refreshAtuinSync = () => { atuinChecks++; };
tree.refreshGcloud = () => { gcloudChecks++; };
tree.followAskedTabs = () => { askedLooks++; };
const ticks = [];
const cx = { timer: { every: (_ms, tick) => ticks.push(tick) } };
tree.startRefreshing(cx);
assert.equal(ticks.length, 7, "the tree polls on seven timers");

polls = 0; atuinChecks = 0; gcloudChecks = 0;
globalThis.shownWindow = { visible: false };
ticks.forEach((tick) => tick(cx));
assert.equal(polls, 0, "a hidden window polls nothing else");
assert.equal(atuinChecks, 1, "the atuin sync check runs while hidden");
assert.equal(gcloudChecks, 1, "the gcloud sign-in check runs while hidden");
assert.equal(askedLooks, 1, "what chats ask to run elsewhere is followed while hidden");

globalThis.shownWindow = { visible: true };
ticks.forEach((tick) => tick(cx));
assert.equal(polls, 4, "a shown window runs every poll");
console.log("PASS herdr-app tree skips polls while the window is hidden");
TEST
node "$scratch/test.mjs"
