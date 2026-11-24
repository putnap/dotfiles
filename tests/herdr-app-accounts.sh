#!/usr/bin/env bash
# herdr-app's tree lists the Claude accounts behind papulab's CLIProxyAPI: each one's 5h and week
# usage, asked through the proxy, and which one new sessions go to. Runs accounts.js in node with
# "herdr" and fetch stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-accounts.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

mkdir -p "$scratch/home/.cli-proxy-api"
echo "mgmt-key" > "$scratch/home/.cli-proxy-api/management-key"
echo "export const home = () => \"$scratch/home\";" > "$scratch/herdr.mjs"
printf 'export const div = () => ({});\nexport const svg = () => ({});\nexport const h_flex = () => ({});\nexport const v_flex = () => ({});\n' > "$scratch/gpui.mjs"
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => stubs[specifier] ? { url: "file://$scratch/" + stubs[specifier], shortCircuit: true } : next(specifier, context),
});
const fresh = async () => (await import("$dotfiles/herdr-app/.config/herdr-app/mods/tree/accounts.js?" + Math.random())).askAccounts;

const credential = (label, index, extra = {}) => ({ provider: "claude", label, auth_index: index, disabled: false, quota_blocked: false, cooldowns: [], ...extra });
const usage = (fiveHours, week, fable) => ({
  five_hour: { utilization: fiveHours, resets_at: "2030-01-01T10:00:00Z" },
  seven_day: { utilization: week, resets_at: "2030-01-05T10:00:00Z" },
  limits: [{ kind: "weekly_scoped", percent: fable, resets_at: "2030-01-06T10:00:00Z", scope: { model: { display_name: "Fable" } } }],
});
let credentials, usages, calls, now = Date.parse("2030-01-01T00:00:00Z");
Date.now = () => now;
const minutes = (n) => { now += n * 60000; };
// usages[index]: a usage body answers 200; a number is a 429 with that Retry-After; none is a 429 without one.
globalThis.fetch = async (url, init) => {
  calls.push([init.method, url, init.headers.Authorization]);
  if (url.endsWith("/credentials")) return { ok: true, json: async () => ({ files: credentials }) };
  const body = usages[JSON.parse(init.body).auth_index];
  if (typeof body === "object") return { ok: true, json: async () => ({ status_code: 200, header: {}, body: JSON.stringify(body) }) };
  const header = body === undefined ? {} : { "Retry-After": [String(body)] };
  return { ok: true, json: async () => ({ status_code: 429, header, body: "" }) };
};
const shape = (accounts) => accounts.map((a) => [a.name, a.active, a.trouble, a.fiveHours?.pct ?? null, a.week?.pct ?? null, a.fable?.pct ?? null]);
const asked = async (ask, open) => { const before = calls.length; await ask(open); return calls.slice(before).filter(([m]) => m === "POST").length; };

// Open, every account is asked; the higher priority one takes new sessions; the Fable week shows beside the whole week.
credentials = [credential("paulius@kodnetas.lt", "p"), credential("paulius.putna@pickitoo.com", "w", { priority: 10 }), credential("codex@x.com", "c", { provider: "codex" })];
usages = { p: usage(12, 30, 3), w: usage(47.4, 25, 52) };
calls = [];
let ask = await fresh();
assert.deepEqual(shape(await ask(true)), [["kodnetas.lt", false, "", 12, 30, 3], ["pickitoo.com", true, "", 47, 25, 52]]);
assert.deepEqual(calls[0], ["GET", "http://papulab.tail0d6b22.ts.net/v8/management/credentials", "Bearer mgmt-key"]);
// The reset shown is the fuller week's: the one that frees the account.
assert.deepEqual((await ask(true)).map((a) => a.resetsAt), ["2030-01-05T10:00:00Z", "2030-01-06T10:00:00Z"]);
assert.equal(calls.length, 3);

// Asked again within 3 minutes, the proxy isn't.
await ask(true);
assert.equal(calls.length, 3);

// Folded, only the account in use is asked; the others wait for the shelf to open.
ask = await fresh();
assert.equal(await asked(ask, false), 1);
assert.deepEqual(shape(await ask(false))[0], ["kodnetas.lt", false, "no usage", null, null, null]);
assert.equal(await asked(ask, true), 1);

// A 429 keeps the last good usage, marked stale, never a made-up 0%.
minutes(3);
usages = { p: usage(13, 30, 3) };
assert.equal(await asked(ask, true), 2);
assert.deepEqual(shape(await ask(true)), [["kodnetas.lt", false, "", 13, 30, 3], ["pickitoo.com", true, "stale", 47, 25, 52]]);
assert.equal((await ask(true))[1].stale, true);

// Each 429 holds the account off twice as long: 6 minutes, then 12; Retry-After: 0 doesn't cut it short.
minutes(3);
assert.equal(await asked(ask, true), 1, "pickitoo held off 6 minutes");
minutes(3);
usages = { p: usage(13, 30, 3), w: 0 };
assert.equal(await asked(ask, true), 2);
minutes(11);
assert.equal(await asked(ask, true), 1, "pickitoo held off 12 minutes");

// A success starts the wait over at 3 minutes and clears the stale mark.
minutes(1);
usages = { p: usage(13, 30, 3), w: usage(50, 25, 52) };
assert.equal(await asked(ask, true), 1);
assert.deepEqual(shape(await ask(true))[1], ["pickitoo.com", true, "", 50, 25, 52]);
assert.equal((await ask(true))[1].stale, false);

// A Retry-After longer than the backoff is kept to.
minutes(3);
usages = { p: usage(13, 30, 3), w: 3600 };
assert.equal(await asked(ask, true), 2);
minutes(59);
assert.equal(await asked(ask, true), 1, "pickitoo held off an hour");
minutes(1);
assert.equal(await asked(ask, true), 1, "pickitoo asked again after the hour");

// A cooling work account hands new sessions to personal.
credentials[1].cooldowns = [{ until: "later" }];
usages = { p: usage(12, 30, 3), w: usage(47.4, 25, 52) };
ask = await fresh();
assert.deepEqual(shape(await ask(true)), [["kodnetas.lt", true, "", 12, 30, 3], ["pickitoo.com", false, "cooling", 47, 25, 52]]);

// The proxy gone, the last good shelf stays.
globalThis.fetch = async () => { throw new Error("offline"); };
minutes(3);
assert.deepEqual(shape(await ask(true)), [["kodnetas.lt", true, "", 12, 30, 3], ["pickitoo.com", false, "cooling", 47, 25, 52]]);

// No proxy ever, no shelf.
ask = await fresh();
assert.deepEqual(await ask(true), []);
TEST
node "$scratch/test.mjs"
echo "herdr-app accounts tests passed: priority picks the account in use, the Fable week shows beside the whole week and the fuller one's reset beside them, each account is asked once per 3 minutes and folded only the one in use, a 429 keeps the last good usage and backs off, a cooling account steps aside, a missing proxy keeps the last shelf"
