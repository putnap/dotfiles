#!/usr/bin/env bash
# herdr-app's tree checks atuin on this Mac and every machine herdr reaches: key, login, capture and
# sync each fail loudly, a key gone from a machine's memory comes back from this Mac, and a problem
# is a toast once, not on every round. Runs atuin-sync.js in node with "herdr" stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-atuin-sync.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/herdr.mjs" <<'STUB'
export const exec = (...args) => globalThis.exec(...args);
export const hc = async () => ({ code: 0, stdout: JSON.stringify(globalThis.listed), stderr: "" });
export const machines = () => globalThis.listed.machines.map((m) => ({ name: m.name, layout: "ready" }));
export const notify = (n) => { globalThis.toasts.push(n); return "id"; };
STUB
printf 'export const div = () => ({});\nexport const h_flex = () => ({});\nexport const v_flex = () => ({});\n' > "$scratch/gpui.mjs"

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => stubs[specifier] ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const { checkAtuinSync, announce, PROBE, parseProbe } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/atuin-sync.js");

const now = Date.parse("2030-01-02T12:00:00Z");
let clock = now;
Date.now = () => clock;
const hoursAgo = (h) => new Date(now - h * 3600000).toISOString();
const probeOut = (r) => [
  "host=" + r.host, "key_path=" + r.keyPath, r.keyTarget ? "key_target=" + r.keyTarget : "", "key=" + r.key,
  r.key === "missing" || r.key === "none" ? "" : "key_sum=" + r.sum, r.loggedIn ? "logged_in=1" : "",
  "transcript_at=" + r.transcript,
  "thread=" + (r.thread ? JSON.stringify({ host: r.host, updated_at: r.thread }) : ""),
].join("\n");

let mac, box, macThreads, calls, seen;
globalThis.listed = { machines: [{ name: "devbox", target: "devbox", via: false }] };
globalThis.exec = async (command, args, options = {}) => {
  calls.push({ command, args, on: options.on ?? null });
  const script = args.at(-1), on = options.on ?? null;
  if (args[0] === "-c" && args[1].startsWith("ssh")) { box.key = "memory"; box.sum = mac.sum; return { code: 0, stdout: "", stderr: "" }; }
  if (script === "atuin threads list --style ndjson") {
    return { code: 0, stdout: macThreads.map((t) => JSON.stringify(t)).join("\n"), stderr: "" };
  }
  if (script.includes("atuin info")) return { code: 0, stdout: probeOut(on === "devbox" ? box : mac), stderr: "" };
  return { code: 0, stdout: "", stderr: "" };
};
const fresh = () => {
  mac = { host: "mac", keyPath: "/Users/me/.local/share/atuin/key", key: "file", sum: "right", loggedIn: true, transcript: hoursAgo(0), thread: hoursAgo(0) };
  box = { host: "box", keyPath: "/home/me/.atuin/data/key", keyTarget: "/run/user/7/atuin/key", key: "memory", sum: "right", loggedIn: true, transcript: hoursAgo(0), thread: hoursAgo(0) };
  macThreads = [{ host: "mac", updated_at: hoursAgo(0) }, { host: "box", updated_at: hoursAgo(0) }];
  calls = [];
  globalThis.toasts = [];
  seen = new Map();
  clock = now;
};
const texts = async () => (await checkAtuinSync(seen)).map((p) => p.text);
// Two rounds an hour apart: before is the scene then, after is now; returns now's problems.
const anHourApart = async (before, after) => {
  clock = now - 3600000; before(); await texts();
  clock = now; after(); return texts();
};

fresh();
assert.deepEqual(await anHourApart(() => {}, () => {}), [], "all well: no problem");

fresh(); box.key = "file"; box.sum = "random";
assert.deepEqual(await texts(), ["devbox: its atuin key isn't this account's"]);

fresh(); box.loggedIn = false;
assert.deepEqual(await texts(), ["devbox: atuin isn't logged in"]);

fresh();
assert.deepEqual(await anHourApart(() => { box.transcript = hoursAgo(1); box.thread = hoursAgo(5); }, () => { box.transcript = hoursAgo(0); }),
  ["devbox: its agents' messages from 1 hour ago aren't captured"], "capture stopped while transcripts move on");

fresh();
assert.deepEqual(await anHourApart(() => { box.transcript = hoursAgo(1); box.thread = hoursAgo(1.05); }, () => { box.thread = hoursAgo(0.05); }), [],
  "a capture a few minutes behind a working agent is in flight");

fresh(); // The box sat idle overnight; an agent there started again this morning.
box.thread = hoursAgo(0); macThreads = [{ host: "mac", updated_at: hoursAgo(0) }, { host: "box", updated_at: hoursAgo(8) }];
assert.deepEqual(await texts(), [], "a box back from a quiet night is a sync in flight");

fresh();
assert.deepEqual(await anHourApart(() => { box.thread = hoursAgo(1); macThreads = [{ host: "box", updated_at: hoursAgo(72) }]; }, () => { box.thread = hoursAgo(0); }),
  ["devbox: its threads from 1 hour ago haven't reached this Mac"], "sync stopped");

fresh(); // An agent writing all along, this Mac half an hour behind it.
assert.deepEqual(await anHourApart(() => { box.thread = hoursAgo(1); macThreads = [{ host: "box", updated_at: hoursAgo(1.5) }]; },
  () => { box.thread = hoursAgo(0); macThreads = [{ host: "box", updated_at: hoursAgo(0.5) }]; }), [], "half an hour behind is a sync in flight");

fresh();
assert.deepEqual(await anHourApart(() => { mac.transcript = hoursAgo(1); mac.thread = hoursAgo(3); }, () => { mac.transcript = hoursAgo(0); }),
  ["this Mac: its agents' messages from 1 hour ago aren't captured"], "this Mac's own capture counts too");

fresh(); box.key = "missing";
assert.deepEqual(await texts(), [], "a key gone after a reboot comes back");
const restore = calls.find((c) => c.args[0] === "-c");
assert.deepEqual(restore.args.slice(2), ["sh", "devbox", "/run/user/7/atuin/key", mac.keyPath], "written where the symlink points, from this Mac's key file");
assert.ok(calls.some((c) => c.on === "devbox" && c.args.at(-1).includes("threads import")), "the gap is imported afterwards");

fresh(); box.key = "missing"; globalThis.listed = { machines: [{ name: "devbox", target: "fly ssh", via: true }] };
assert.deepEqual(await texts(), ["devbox: its key is gone from memory and couldn't be put back"], "no ssh, no restore: said");
globalThis.listed = { machines: [{ name: "devbox", target: "devbox", via: false }] };

fresh(); globalThis.exec = async () => { throw new Error("unreachable"); };
assert.deepEqual(await texts(), ["this Mac: atuin doesn't answer (atuin info)"]);

const p = (key, text) => ({ key, text });
globalThis.toasts = [];
announce([], [p("devbox:sync", "devbox: … for 2 hours")]);
announce([p("devbox:sync", "devbox: … for 2 hours")], [p("devbox:sync", "devbox: … for 3 hours")]);
assert.equal(globalThis.toasts.length, 1, "the same problem, an hour older, is no new toast");
announce([p("devbox:sync", "x")], []);
assert.deepEqual(globalThis.toasts.map((t) => t.level), ["error", "success"], "its end is said too");
// The probe itself under dash, a Linux box's sh: a title's \\n stays inside the thread's JSON.
const { execFileSync } = await import("node:child_process");
const probed = parseProbe(execFileSync("/bin/dash", ["-c", PROBE], { encoding: "utf8", env: { PATH: "$scratch/bin:/usr/bin:/bin", HOME: "$scratch" } }));
assert.equal(probed.threadAt, Date.parse("2030-01-02T11:00:00Z"), "a thread whose title has a line break is read whole");
console.log("ok");
TEST
mkdir -p "$scratch/bin"
cat > "$scratch/bin/atuin" <<'STUB'
#!/bin/sh
case "$1" in
  info) printf 'key path: /nowhere/key\nhost id: box\n' ;;
  threads) printf '%s\n' '{"host":"box","updated_at":"2030-01-02T11:00:00Z","title":"line one\nline two"}' ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$scratch/bin/atuin"
node "$scratch/test.mjs"
