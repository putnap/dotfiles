#!/usr/bin/env bash
# The tree's git asks (mods/tree/git.js). herdr-core runs
# 16 programs at once and refuses the rest, so many folders are asked about a few at a time and
# every one gets its answer. An ask that fails keeps the checkout it knew, so its space stays in
# its repository's folder; git saying the folder is outside git clears it.
# Runs it in node with the "herdr" module stubbed: git is canned.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
tree=$dotfiles/herdr-app/.config/herdr-app/mods/tree
scratch=$(mktemp -d /tmp/herdr-app-tree-git.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/herdr.mjs" <<'STUB'
export const state = { running: 0, git: "ok" };
const GIT = {
  ok: (folder) => ({ code: 0, stdout: `${folder}\n/repo/.git\nmain\n`, stderr: "" }),
  outside: () => ({ code: 128, stdout: "", stderr: "fatal: not a git repository (or any of the parent directories): .git" }),
  refused: () => { throw new Error("16 execs are running already"); },
};
export const exec = async (command, args, options = {}) => {
  if (state.running >= 16) throw new Error("16 execs are running already");
  state.running++;
  await new Promise((done) => setTimeout(done, 1));
  state.running--;
  return args[0] === "rev-parse" ? GIT[state.git](options.cwd) : { code: 0, stdout: "", stderr: "" };
};
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
registerHooks({
  resolve: (specifier, context, next) => specifier === "herdr" ? { url: "file://$scratch/herdr.mjs", shortCircuit: true } : next(specifier, context),
});
const { state } = await import("herdr");
const { Git } = await import("$tree/git.js");

const folders = Array.from({ length: 40 }, (_, i) => ({ machine: "devbox", folder: "/w/" + i }));
const git = new Git();
await git.refresh(folders, []);
const unknown = folders.filter((f) => !git.checkout("devbox", f.folder));
if (unknown.length > 0) {
  console.error("FAIL:", unknown.length, "of 40 folders asked about at once had no checkout, wanted every one answered");
  process.exit(1);
}

// Each later ask comes after the checkout's 30 seconds have passed.
const realNow = Date.now;
const askAgainAs = async (answer, minutesOn) => {
  state.git = answer;
  Date.now = () => realNow() + minutesOn * 60000;
  await git.refresh([folders[0]], []);
};
await askAgainAs("refused", 1);
if (git.checkout("devbox", "/w/0")?.branch !== "main") {
  console.error("FAIL: after an ask that failed the checkout was", git.checkout("devbox", "/w/0"), "wanted the one it knew");
  process.exit(1);
}
await askAgainAs("outside", 2);
if (git.checkout("devbox", "/w/0") !== null) {
  console.error("FAIL: a folder git says is outside git kept", git.checkout("devbox", "/w/0"), "wanted none");
  process.exit(1);
}

console.log("ok herdr-app tree git");
TEST
node "$scratch/test.mjs"
