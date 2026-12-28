#!/usr/bin/env bash
# The tree's git asks (mods/tree/git.js) and agent names (mods/tree/prompts.js). herdr-core runs
# 16 programs at once and refuses the rest, so many folders are asked about a few at a time and
# every one gets its answer. An ask that fails keeps the checkout it knew, so its space stays in
# its repository's folder; git saying the folder is outside git clears it. A Claude agent whose
# terminal is still titled "Claude Code" is named by its transcript's first prompt, read once per
# machine; one with a title of its own, another app's, and one with no prompt yet are left alone.
# Runs both in node with the "herdr" module stubbed: git and the transcripts are canned.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
tree=$dotfiles/herdr-app/.config/herdr-app/mods/tree
scratch=$(mktemp -d /tmp/herdr-app-tree-git.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/herdr.mjs" <<'STUB'
export const state = { running: 0, git: "ok", reads: [] };
const PIDS = { t1: 11, "devbox/t2": 22, "devbox/t3": 33, "devbox/t5": 55 };
export const hc = async ([, address]) => ({ code: 0, stderr: "", stdout: JSON.stringify({ foreground: { pid: PIDS[address] } }) });
const TRANSCRIPTS = {
  null: '11 {"type":"last-prompt","lastPrompt":"fix the flaky sync test\\nand more"}\n',
  devbox: '22 {"type":"last-prompt","lastPrompt":"move the sandbox to typescript"}\n33 \n',
};
const GIT = {
  ok: (folder) => ({ code: 0, stdout: `${folder}\n/repo/.git\nmain\n`, stderr: "" }),
  outside: () => ({ code: 128, stdout: "", stderr: "fatal: not a git repository (or any of the parent directories): .git" }),
  refused: () => { throw new Error("16 execs are running already"); },
};
export const exec = async (command, args, options = {}) => {
  if (command === "sh") {
    state.reads.push({ on: options.on, pids: args.slice(3) });
    return { code: 0, stdout: TRANSCRIPTS[options.on], stderr: "" };
  }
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
const { askFirstPrompts } = await import("$tree/prompts.js");

const folders = Array.from({ length: 40 }, (_, i) => ({ machine: "devbox", folder: "/w/" + i }));
const git = new Git();
await git.refresh(folders, [], []);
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
  await git.refresh([folders[0]], [], []);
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

const agent = (address, title, app = "claude-code") => ({ address, title, app });
const prompts = await askFirstPrompts([agent("t1", "Claude Code"), agent("devbox/t2", "Claude Code"), agent("devbox/t3", "Claude Code"), agent("devbox/t4", "obs dash"), agent("devbox/t5", "Claude Code", "codex")]);
const wanted = { t1: "fix the flaky sync test", "devbox/t2": "move the sandbox to typescript" };
if (JSON.stringify(prompts) !== JSON.stringify(wanted)) {
  console.error("FAIL: first prompts were", prompts, "wanted", wanted);
  process.exit(1);
}
const reads = JSON.stringify(state.reads);
if (reads !== JSON.stringify([{ on: null, pids: ["11"] }, { on: "devbox", pids: ["22", "33"] }])) {
  console.error("FAIL: transcripts were read as", reads, "wanted one read per machine, of its untitled Claude agents");
  process.exit(1);
}
console.log("ok herdr-app tree git");
TEST
node "$scratch/test.mjs"
