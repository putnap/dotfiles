#!/usr/bin/env bash
# herdr-app's tree watches this Mac's gcloud sign-in: one that ran out is a toast once, with the
# sign-in a click away, being offline is no alarm, and a login goes on to every machine that lacks
# it. Runs gcloud.js in node with "herdr" stubbed, and its two shell scripts with gcloud and ssh stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-gcloud.XXXXXX)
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
import { execFileSync, spawnSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => stubs[specifier] ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const { checkGcloud, signIn, announce, FINGERPRINT, SHARE } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/gcloud.js");

// The world: this Mac's sign-in and network, each machine's login, and whether a copy arrives.
let world, calls;
const ok = (stdout = "") => ({ code: 0, stdout, stderr: "" });
const failed = { code: 1, stdout: "", stderr: "" };
globalThis.exec = async (command, args, options = {}) => {
  calls.push({ command, args, on: options.on ?? null });
  if (command === "gcloud") return ok();
  const script = args[1];
  if (script === FINGERPRINT) {
    const machine = options.on ?? "mac";
    if (world.unreachable.includes(machine)) throw new Error("unreachable");
    return ok(world.logins[machine] + "\\n");
  }
  if (script === SHARE) {
    if (!world.copyArrives) return failed;
    world.logins[args[3]] = world.logins.mac;
    return ok();
  }
  if (script.includes("curl")) return world.online ? ok() : failed;
  return world.signedIn ? ok() : failed;
};
const fresh = () => {
  world = { signedIn: true, online: true, copyArrives: true, unreachable: [], logins: { mac: "today", devbox: "today", papulab: "today" } };
  calls = [];
  globalThis.toasts = [];
  globalThis.listed = { machines: [{ name: "devbox", target: "devbox", via: false }, { name: "papulab", target: "papulab", via: false }] };
};
const shares = () => calls.filter((c) => c.args?.[1] === SHARE).map((c) => c.args[3]);

fresh();
assert.deepEqual(await checkGcloud(), { login: "signed-in", unshared: [] }, "all well");
assert.deepEqual(shares(), [], "a machine with this Mac's login is left alone");

fresh(); world.logins.devbox = "yesterday";
assert.deepEqual(await checkGcloud(), { login: "signed-in", unshared: [] }, "a machine on an older login gets today's");
assert.deepEqual(shares(), ["devbox"], "only that machine, over its ssh destination");

fresh(); world.logins.devbox = "yesterday"; world.copyArrives = false;
assert.deepEqual(await checkGcloud(), { login: "signed-in", unshared: ["devbox"] }, "a copy that didn't arrive is said");

fresh(); world.logins.devbox = "yesterday"; globalThis.listed.machines[0] = { name: "devbox", target: "fly ssh", via: true };
assert.deepEqual(await checkGcloud(), { login: "signed-in", unshared: ["devbox"] }, "no ssh, no copy: said");
assert.deepEqual(shares(), []);

fresh(); world.logins.devbox = "yesterday"; world.unreachable = ["devbox"];
assert.deepEqual(await checkGcloud(), { login: "signed-in", unshared: [] }, "herdr shows a machine it can't reach");

fresh(); world.signedIn = false; world.logins.devbox = "yesterday";
assert.deepEqual(await checkGcloud(), { login: "signed-out", unshared: [] }, "a sign-in that ran out");
assert.deepEqual(shares(), [], "a login that ran out goes nowhere");

fresh(); world.signedIn = false; world.online = false;
assert.deepEqual(await checkGcloud(), { login: "offline", unshared: [] }, "no network is not a sign-in that ran out");

fresh();
await signIn();
assert.deepEqual(calls[0].args, ["auth", "login", "--update-adc"], "one sign-in for gcloud and ADC");

const signedIn = { login: "signed-in", unshared: [] };
const signedOut = { login: "signed-out", unshared: [] };
const offline = { login: "offline", unshared: [] };
fresh();
announce(signedIn, signedOut);
announce(signedOut, signedOut);
assert.equal(globalThis.toasts.length, 1, "said once, not on every round");
assert.deepEqual(globalThis.toasts[0].action, { name: "tree.gcloud-sign-in" }, "the toast signs in when clicked");
announce(signedOut, signedIn);
assert.deepEqual(globalThis.toasts.map((t) => t.level), ["error", "success"], "its end is said too");
fresh();
announce(signedIn, offline);
announce(offline, signedIn);
assert.deepEqual(globalThis.toasts, [], "going offline and back says nothing");
announce(signedIn, { login: "signed-in", unshared: ["devbox"] });
announce({ login: "signed-in", unshared: ["devbox"] }, { login: "signed-in", unshared: ["devbox"] });
assert.deepEqual(globalThis.toasts.map((t) => t.body), ["devbox doesn't have this Mac's gcloud login."], "a machine left out is said once");

// The scripts themselves, with gcloud and ssh stubbed: under dash, a Linux box's sh.
const env = { PATH: "$scratch/bin:/usr/bin:/bin", HOME: "$scratch/home", SSH_LOG: "$scratch/ssh" };
const fingerprint = () => execFileSync("/bin/dash", ["-c", FINGERPRINT], { encoding: "utf8", env }).trim();
const before = fingerprint();
assert.match(before, /^[0-9a-f]{64}$/);
assert.equal(fingerprint(), before, "the same login reads the same");
writeFileSync("$scratch/home/.config/gcloud/application_default_credentials.json", '{"refresh_token":"adc-tomorrow"}');
assert.notEqual(fingerprint(), before, "another ADC login is another login");

assert.equal(spawnSync("/bin/sh", ["-c", SHARE, "sh", "devbox"], { env }).status, 0);
const sent = (n) => readFileSync("$scratch/ssh." + n, "utf8");
assert.equal(sent("1.args"), "-o BatchMode=yes devbox sh -lc 'gcloud auth activate-refresh-token me@example.com'\\n", "gcloud's login, for this Mac's account");
assert.equal(sent("1.stdin"), "cli-token\\n", "the token on stdin, not in the command");
assert.match(sent("2.args"), /application_default_credentials\\.json/);
assert.equal(sent("2.stdin"), '{"refresh_token":"adc-tomorrow"}', "ADC as this Mac has it");
assert.notEqual(spawnSync("/bin/sh", ["-c", SHARE, "sh", "down"], { env }).status, 0, "a machine ssh can't reach fails the copy");
console.log("ok");
TEST

mkdir -p "$scratch/bin" "$scratch/home/.config/gcloud"
printf '{"refresh_token":"adc-today"}' > "$scratch/home/.config/gcloud/application_default_credentials.json"
cat > "$scratch/bin/gcloud" <<'STUB'
#!/bin/sh
case "$*" in
  "config get account") echo me@example.com ;;
  "auth print-refresh-token") echo cli-token ;;
  *) exit 1 ;;
esac
STUB
# Keeps each call's arguments and stdin; the machine "down" refuses.
cat > "$scratch/bin/ssh" <<'STUB'
#!/bin/sh
[ "$3" != down ] || exit 255
n=$(($(cat "$SSH_LOG.count" 2>/dev/null || echo 0) + 1))
echo "$n" > "$SSH_LOG.count"
echo "$*" > "$SSH_LOG.$n.args"
cat > "$SSH_LOG.$n.stdin"
STUB
chmod +x "$scratch/bin/gcloud" "$scratch/bin/ssh"
node "$scratch/test.mjs"
