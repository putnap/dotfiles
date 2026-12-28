#!/usr/bin/env bash
# herdr-app's tree sidebar, its Reviews shelf (mods/tree/reviews.js): only the pull requests
# Linear follows are counted, and what changed between two answers is what gets a toast: a
# review newly asked of you, your own pull request's checks turning red, its approval. An
# answer that says the same as before says nothing, and GitHub failing answers null.
# Node runs the module with "herdr" and the gpui modules stubbed; gh answers from the test.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
mod=$dotfiles/herdr-app/.config/herdr-app/mods/tree
scratch=$(mktemp -d /tmp/herdr-app-tree-reviews.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export const div = element, svg = element, h_flex = element, v_flex = element;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
export const exec = async () => globalThis.gh;
export const openOverlay = () => {}, readTextFile = async () => "{}", appHome = () => "/";
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => specifier in stubs ? { url: \`file://$scratch/\${stubs[specifier]}\`, shortCircuit: true } : next(specifier, context),
});
const { askReviews, reviewEvents, hasReviews } = await import("$mod/reviews.js");
const fail = (message) => { console.error("FAIL:", message); process.exit(1); };
const same = (got, want, what) => { if (JSON.stringify(got) !== JSON.stringify(want)) fail(\`\${what}: got \${JSON.stringify(got)}, wanted \${JSON.stringify(want)}\`); };

// GitHub's answer: #1 and #3 are followed by Linear (it commented), #2 is not.
const pr = (number, commenter, checks, decision) => ({ number, title: \`pr \${number}\`, url: \`u\${number}\`, reviewDecision: decision, comments: { nodes: [{ author: { login: commenter } }] }, commits: { nodes: [{ commit: { statusCheckRollup: { state: checks } } }] } });
const answer = (waiting, mine) => ({ code: 0, stdout: JSON.stringify({ data: { waiting: { nodes: waiting }, mine: { nodes: mine } } }), stderr: "" });

globalThis.gh = answer([pr(1, "linear-code", "SUCCESS", null), pr(2, "someone", "SUCCESS", null)], [pr(3, "linear-code", "SUCCESS", null)]);
const before = await askReviews();
same(before, { waiting: [{ number: 1, title: "pr 1", url: "u1", failing: false, approved: false }], mine: [{ number: 3, title: "pr 3", url: "u3", failing: false, approved: false }] }, "only what Linear follows");
same(hasReviews(before), true, "one waiting is something to say");
same(reviewEvents(before, before), [], "the same answer again says nothing");

globalThis.gh = answer([pr(1, "linear-code", "SUCCESS", null), pr(4, "linear-code", "SUCCESS", null)], [pr(3, "linear-code", "FAILURE", "APPROVED")]);
const after = await askReviews();
same(reviewEvents(before, after), [
  { title: "Review requested", body: "#4 pr 4", level: "info" },
  { title: "Checks failing", body: "#3 pr 3", level: "error" },
  { title: "Approved", body: "#3 pr 3", level: "success" },
], "what changed");
same(reviewEvents(after, after), [], "still failing and approved says nothing more");

globalThis.gh = { code: 1, stdout: "", stderr: "no network" };
same(await askReviews(), null, "GitHub failing is no answer, not an empty one");

console.log("PASS herdr-app tree reviews");
TEST

node "$scratch/test.mjs"
