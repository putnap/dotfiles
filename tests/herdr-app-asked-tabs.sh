#!/usr/bin/env bash
# A chat asks for a session on another machine: agents/.local/bin/herdr-tab leaves the request as a label on the chat's
# terminal, and herdr-app's sidebar (mods/tree/asked-tabs.js) says so once, shows the whole command, and starts it only
# when allowed: on that machine (mac: this computer), in the folder asked for, in the chat's project, without taking the
# focus. The chat is told of a refusal or a failed start. What was started reports with herdr-tab --report, typed into the
# chat that asked; a report from anything else goes nowhere. A label that is no request is ignored.
# Runs the script with hc stubbed, and the module in node with "herdr" stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-asked-tabs.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
fail() { echo "FAIL: $1"; exit 1; }

# hc label TERMINAL KEY=VALUE writes the label to $LABELS.
mkdir "$scratch/bin"
printf '#!/bin/sh\nprintf "%%s\\n%%s" "$2" "$3" > "$LABELS"\n' > "$scratch/bin/hc"
chmod +x "$scratch/bin/hc"
export PATH="$scratch/bin:$PATH" HC_TERMINAL_ID=t11
herdr_tab() { LABELS="$scratch/$1" "$dotfiles/agents/.local/bin/herdr-tab" "${@:2}" >/dev/null 2>&1; }
prompt=$'Look at "the form".\n\nThen: it\'s done, say ąč $HOME'
herdr_tab papulab --on papulab --cwd dotfiles -- claude --chrome "$prompt" || fail "it could not ask"
herdr_tab mac --on mac -- claude hi || fail "it could not ask for the Mac"
HERDR_ASKED_BY=devbox/t11 herdr_tab report --report $'All "fine",\nbrand is required' || fail "it could not report"
if herdr_tab none --report "nobody asked"; then fail "a session nobody asked for reported"; fi
if herdr_tab none --on papulab claude; then fail "no --, yet it asked"; fi

cat > "$scratch/herdr.mjs" <<'STUB'
import { execFileSync } from "node:child_process";
const world = globalThis.world;
export const hc = async (args) => {
  world.hc.push(args);
  return { code: 0, stdout: args[0] === "run" ? '{"address":"papulab/t90"}' : "", stderr: "" };
};
// Each machine's home is a folder of its own here; one that isn't there is out of reach.
export const exec = async (command, args, { on }) => {
  if (!world.homes[on ?? "mac"]) throw new Error("unknown machine " + on);
  try {
    return { code: 0, stdout: execFileSync(command, args, { encoding: "utf8", stdio: "pipe", env: { ...process.env, HOME: world.homes[on ?? "mac"] } }), stderr: "" };
  } catch (error) {
    return { code: 1, stdout: "", stderr: error.stderr };
  }
};
export const terminals = () => world.terminals;
export const notify = (n) => world.toasts.push(n);
export const shared = (key) => world.shared[key] ?? null;
export const setShared = (key, value) => { world.shared[key] = value; };
export const theme = () => ({});
export const props = () => ({ overlay: "o1" });
export const closeOverlay = (overlay) => world.closed.push(overlay);
const nothing = () => null;
export const run = nothing, spaces = () => [], panes = () => [], focused = nothing, openOverlay = nothing, readTextFile = nothing, appHome = nothing, agents = () => [], machines = () => [];
STUB
# Elements record the calls made on them, so a test can read and click what was drawn.
cat > "$scratch/gpui.mjs" <<'STUB'
const element = () => {
  const drawn = { calls: [], kids: [] };
  const el = new Proxy(drawn, {
    get(target, name) {
      if (name in target || typeof name === "symbol" || name === "then") return target[name];
      if (name === "child") return (child) => (target.kids.push(child), el);
      if (name === "children") return (children) => (target.kids.push(...children), el);
      return (...args) => (target.calls.push([name, ...args]), el);
    },
  });
  return el;
};
export const div = element, svg = element, v_flex = element, h_flex = element;
STUB
printf '%s' "$prompt" > "$scratch/prompt"
mkdir -p "$scratch/home-papulab/dotfiles" "$scratch/home-mac"
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import { readFileSync, realpathSync } from "node:fs";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({ resolve: (s, c, n) => stubs[s] ? { url: "file://$scratch/" + stubs[s], shortCircuit: true } : n(s, c) });
const homes = { papulab: realpathSync("$scratch/home-papulab"), mac: realpathSync("$scratch/home-mac") };
const world = globalThis.world = { hc: [], toasts: [], shared: {}, closed: [], terminals: [], homes };
const { requestsToOpen, announceRequests, AskedTabDialog, reportsToPass, passReport } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/asked-tabs.js");

// What herdr-tab left: { key: value }, on its own terminal.
const label = (file) => {
  const [terminal, ...rest] = readFileSync("$scratch/" + file, "utf8").split("\\n");
  assert.equal(terminal, "t11");
  const [key, ...value] = rest.join("\\n").split("=");
  return { [key]: value.join("=") };
};
const prompt = readFileSync("$scratch/prompt", "utf8");
const terminal = (address, labels, state = "live") => ({ address, state, title: "Trendyol onboarding", labels });
const asks = { ...label("papulab"), "herdr.project": "Trendyol" };
world.terminals = [
  terminal("devbox/t11", asks), terminal("devbox/t12", asks, "finished"), terminal("devbox/t13", {}), terminal("devbox/t14", { "herdr.open-tab": "yes" }),
  terminal("devbox/t15", { "herdr.open-tab": "null" }), terminal("devbox/t16", { "herdr.open-tab": '{"id":"a","machine":"mac","folder":"","command":"rm"}' }),
  terminal("devbox/t17", label("mac")),
];
const [toPapulab, toMac, ...others] = requestsToOpen();
assert.deepEqual([toPapulab.asker, toPapulab.machine, toPapulab.folder, toPapulab.command], ["devbox/t11", "papulab", "dotfiles", ["claude", "--chrome", prompt]], "the request, word for word");
assert.deepEqual([toMac.machine, others], ["mac", []], "and no others");
announceRequests([toPapulab], []);
announceRequests([toPapulab], [toPapulab.id]);
assert.equal(world.toasts.length, 1, "said once");

const texts = (el) => (el?.kids ?? []).flatMap((kid) => typeof kid === "string" ? [kid] : texts(kid));
const drawnWith = (el, id) => el?.calls?.some(([name, value]) => name === "id" && value === id) ? el : (el?.kids ?? []).map((kid) => drawnWith(kid, id)).find(Boolean);
const click = async (request, id) => {
  world.hc = [];
  let done;
  drawnWith(new AskedTabDialog(request).render(), id).calls.find(([name]) => name === "on_click")[1]({}, { spawn: (body) => { done = body(); } });
  await done;
};
const started = () => world.hc.find(([command]) => command === "run");
const after = (args, option) => args.includes(option) ? args[args.indexOf(option) + 1] : null;
const dialog = new AskedTabDialog(toPapulab).render();
assert.equal(texts(drawnWith(dialog, "asked-tab-command")).join("\\n").replaceAll("\\n \\n", "\\n\\n"), 'claude --chrome "' + prompt + '"', "the whole command is shown");
assert.ok(texts(dialog).some((text) => text.includes("papulab")) && texts(dialog).some((text) => text.includes("devbox/t11")), "and where it runs, and who asks");
assert.deepEqual(world.hc, [], "shown, nothing has started");

const forgotten = ["label", "devbox/t11", "herdr.open-tab="];
await click(toPapulab, "asked-tab-allow");
assert.deepEqual(world.hc[0], forgotten, "answered, it is asked no more");
assert.deepEqual([after(started(), "--on"), after(started(), "--cwd")], ["papulab", homes.papulab + "/dotfiles"], "on that machine, in the folder from its home");
assert.ok(started().includes("herdr.project=Trendyol"), "in the chat's project");
assert.deepEqual(started().slice(-5), ["env", "HERDR_ASKED_BY=devbox/t11", "claude", "--chrome", prompt]);
assert.ok(!world.hc.some(([command]) => command === "send"), "started, the chat is left alone");
assert.equal(world.shared["tree.started-chat"], undefined, "and your focus stays where it is");
assert.deepEqual(world.closed, ["o1"]);

// Its report reaches the chat that asked, across machines that don't know each other.
world.terminals = [terminal("papulab/t90", label("report")), terminal("papulab/t91", label("report"))];
const [report, stray] = reportsToPass();
world.hc = [];
await passReport(report);
assert.deepEqual(world.hc[0], ["label", "papulab/t90", "herdr.report="], "passed once");
assert.deepEqual(world.hc[1].slice(0, 2), ["send", "devbox/t11"]);
assert.ok(world.hc[1][2].endsWith('\\nAll "fine",\\nbrand is required'), "word for word");
world.hc = [];
await passReport(stray);
assert.ok(!world.hc.some(([command]) => command === "send"), "what you didn't allow can't type into a chat");

await click(toMac, "asked-tab-allow");
assert.deepEqual([after(started(), "--on"), after(started(), "--cwd")], [null, homes.mac], "mac is this computer; without a folder, its home");

for (const [request, why] of [[{ ...toPapulab, folder: "nowhere" }, /nowhere/], [{ ...toPapulab, machine: "moon" }, /unknown machine moon/]]) {
  await click(request, "asked-tab-allow");
  assert.equal(started(), undefined);
  assert.match(world.hc.at(-1).join(" "), why, "the chat hears why it did not start");
}
await click(toPapulab, "asked-tab-refuse");
assert.equal(started(), undefined, "refused, nothing starts");
assert.deepEqual(world.hc[0], forgotten);
assert.match(world.hc.at(-1).join(" "), /^send devbox\/t11 .*refused/, "and the chat hears it");
console.log("ok herdr-app asked tabs");
TEST
node "$scratch/test.mjs"
