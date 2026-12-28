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
Date.now = () => now;
const hoursAgo = (h) => new Date(now - h * 3600000).toISOString();
// A machine's quiet session: its transcript's last message and atuin's copy of it there ("" when missing).
const session = (id, transcript, thread = transcript) => ({ id, transcript, thread });
const probeOut = (r) => [
  "host=" + r.host, "key_path=" + r.keyPath, r.keyTarget ? "key_target=" + r.keyTarget : "", "key=" + r.key,
  r.key === "missing" || r.key === "none" ? "" : "key_sum=" + r.sum, r.loggedIn ? "logged_in=1" : "",
  ...r.sessions.map((s) => \`session=\${s.id} \${s.transcript} \${s.thread}\`),
].join("\\n");

let mac, box, onMac, calls;
globalThis.listed = { machines: [{ name: "devbox", target: "devbox", via: false }] };
const answering = globalThis.exec = async (command, args, options = {}) => {
  calls.push({ command, args, on: options.on ?? null });
  const on = options.on ?? null;
  if (args[0] === "-c" && args[1].startsWith("ssh")) { box.key = "memory"; box.sum = mac.sum; return { code: 0, stdout: "", stderr: "" }; }
  if (args[1].includes("atuin info")) return { code: 0, stdout: probeOut(on === "devbox" ? box : mac), stderr: "" };
  if (args[1].includes("for id;")) return { code: 0, stdout: args.slice(3).map((id) => \`\${id} \${onMac[id] ?? ""}\`).join("\\n"), stderr: "" };
  return { code: 0, stdout: "", stderr: "" };
};
const fresh = () => {
  mac = { host: "mac", keyPath: "/Users/me/.local/share/atuin/key", key: "file", sum: "right", loggedIn: true, sessions: [session("m1", hoursAgo(1))] };
  box = { host: "box", keyPath: "/home/me/.atuin/data/key", keyTarget: "/run/user/7/atuin/key", key: "memory", sum: "right", loggedIn: true,
    sessions: [session("b1", hoursAgo(2)), session("b2", hoursAgo(5))] };
  onMac = { b1: hoursAgo(2), b2: hoursAgo(5) };
  calls = [];
  globalThis.toasts = [];
};
const texts = async () => (await checkAtuinSync()).map((p) => p.text);

fresh();
assert.deepEqual(await texts(), [], "all well: no problem");

fresh(); box.sessions = []; mac.sessions = [];
assert.deepEqual(await texts(), [], "a quiet day: nothing to check, nothing said");

fresh(); box.key = "file"; box.sum = "random";
assert.deepEqual(await texts(), ["devbox: its atuin key isn't this account's"]);

fresh(); box.loggedIn = false;
assert.deepEqual(await texts(), ["devbox: atuin isn't logged in"]);

fresh(); box.sessions[0].thread = "";
assert.deepEqual(await texts(), ["devbox: its session from 2 hours ago isn't captured"], "a session atuin never saw");

fresh(); box.sessions = [session("b1", hoursAgo(2), hoursAgo(2.5)), session("b2", hoursAgo(5), hoursAgo(6))];
assert.deepEqual(await texts(), ["devbox: its 2 sessions since 5 hours ago aren't captured"],
  "capture that stopped partway through a session");

fresh(); mac.sessions = [session("m1", new Date(now - 45 * 60000).toISOString(), "")];
assert.deepEqual(await texts(), ["this Mac: its session from 45 minutes ago isn't captured"], "this Mac's own capture counts too");

fresh(); delete onMac.b1;
assert.deepEqual(await texts(), ["devbox: its session from 2 hours ago hasn't reached this Mac"], "sync stopped");

fresh(); onMac.b2 = hoursAgo(5.5);
assert.deepEqual(await texts(), ["devbox: its session from 5 hours ago hasn't reached this Mac"], "this Mac holds an older copy");

fresh(); box.sessions[0].thread = ""; delete onMac.b1;
assert.deepEqual(await texts(), ["devbox: its session from 2 hours ago isn't captured"], "not captured is said once, not as unsynced too");

fresh(); box.sessions = [session("b1", hoursAgo(2), new Date(now - 2 * 3600000 - 20000).toISOString())];
assert.deepEqual(await texts(), [], "a copy seconds short of the transcript is whole");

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

fresh(); { globalThis.exec = async (command, args, options) => (String(args[1]).includes("for id;") ? Promise.reject(new Error("sh took longer than 30 s")) : answering(command, args, options)); }
assert.equal(await checkAtuinSync(), null, "a round that can't finish says nothing, rather than that the sync is broken");

const p = (key, text) => ({ key, text });
globalThis.toasts = [];
announce([], [p("devbox:sync", "devbox: … for 2 hours")]);
announce([p("devbox:sync", "devbox: … for 2 hours")], [p("devbox:sync", "devbox: … for 3 hours")]);
assert.equal(globalThis.toasts.length, 1, "the same problem, an hour older, is no new toast");
announce([p("devbox:sync", "x")], []);
assert.deepEqual(globalThis.toasts.map((t) => t.level), ["error", "success"], "its end is said too");
// The probe itself under dash, a Linux box's sh, on a home with a quiet session, a busy one and one
// without messages: only the quiet one is read, whole, though its title has a \\n.
const { execFileSync } = await import("node:child_process");
const probed = parseProbe(execFileSync("/bin/dash", ["-c", PROBE], { encoding: "utf8", env: { PATH: "$scratch/bin:/usr/bin:/bin", HOME: "$scratch" } }));
assert.deepEqual(probed.sessions, [{ id: "quiet", transcriptAt: Date.parse("2030-01-02T10:00:00Z"), threadAt: Date.parse("2030-01-02T10:00:00Z") }]);
// Right after its daemon starts atuin fails every lookup: that round compares no session.
const starting = parseProbe(execFileSync("/bin/dash", ["-c", PROBE], { encoding: "utf8", env: { PATH: "$scratch/bin:/usr/bin:/bin", HOME: "$scratch", ATUIN_STARTING: "1" } }));
assert.equal(starting.host, "box", "the rest of the probe still answers");
assert.deepEqual(starting.sessions, [], "no session reads as uncaptured while atuin's threads don't answer");
console.log("ok");
TEST
mkdir -p "$scratch/bin" "$scratch/.claude/projects/-home-me-app"
cat > "$scratch/bin/atuin" <<'STUB'
#!/bin/sh
case "$1 $2" in
  info*) printf 'key path: /nowhere/key\nhost id: box\n' ;;
  "threads show") [ -z "${ATUIN_STARTING:-}" ] || exit 1; [ "$3" = quiet ] || [ "$3" = latest ] || exit 1; printf '%s\n' '{"kind":"session","session_id":"quiet","updated_at":"2030-01-02T10:00:00Z","title":"line one\nline two"}' '{"kind":"message","updated_at":"2020-01-01T00:00:00Z"}' ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$scratch/bin/atuin"
projects="$scratch/.claude/projects/-home-me-app"
# The request that was never answered is Claude Code's bookkeeping, not a message atuin captures.
printf '%s\n' '{"type":"user","timestamp":"2030-01-02T09:00:00Z"}' '{"type":"assistant","timestamp":"2030-01-02T10:00:00Z"}' '{"type":"api-request","timestamp":"2030-01-02T10:03:00Z"}' > "$projects/quiet.jsonl"
printf '%s\n' '{"type":"summary"}' > "$projects/empty.jsonl"
touch -t "$(date -v-2H +%Y%m%d%H%M 2>/dev/null || date -d '2 hours ago' +%Y%m%d%H%M)" "$projects/quiet.jsonl" "$projects/empty.jsonl"
printf '%s\n' '{"type":"user","timestamp":"2030-01-02T11:59:00Z"}' > "$projects/busy.jsonl"
touch -t "$(date -v-5M +%Y%m%d%H%M 2>/dev/null || date -d '5 minutes ago' +%Y%m%d%H%M)" "$projects/busy.jsonl"
node "$scratch/test.mjs"
