// Making a worktree: the git-worktree dialog's way, which the Linear hub uses without a dialog.
// Herdr won't import across mod folders, so both mods hold this file; keep them the same
// (tests/herdr-app-worktree-create-copies.sh fails when they differ).

import { run, exec } from "herdr";

// A new checkout of `branch` (made from HEAD when there is no such branch), opened as a space
// whose first tab `tab` runs `argv` after the repo's setup. Answers what went wrong, or "".
export async function createWorktree(repo, branch, tab, argv, on) {
  const path = await checkoutPath(repo, branch, on);
  const exists = (await git(repo.main, ["show-ref", "--verify", "--quiet", `refs/heads/${branch}`], on)).ok;
  const add = exists ? ["worktree", "add", path, branch] : ["worktree", "add", "-b", branch, path, "HEAD"];
  const r = await git(repo.top, add, on, 600_000);
  if (!r.ok) return r.err || "git worktree add failed.";
  const setup = await worktreeSetup(repo.main, on);
  // Leave spaces unnamed so they follow the checkout folder and nest under the repo.
  run("space.new", { folder: path, machine: spaceMachine(on), tab, argv: afterSetup(setup, argv) });
  return "";
}

// Every checkout of a repo (`git worktree list`), the main one first, then
// the most recently committed: { path, branch, main, at }.
export async function checkouts(repo, on) {
  const list = await git(repo.main, ["worktree", "list", "--porcelain"], on);
  if (!list.ok) return [];
  const refs = await git(repo.main, ["for-each-ref", "--format=%(refname:short)%09%(committerdate:unix)", "refs/heads"], on);
  const when = new Map(refs.out.split("\n").map((l) => l.split("\t")).map(([b, at]) => [b, Number(at) || 0]));
  const out = [];
  for (const block of list.out.split(/\n\n+/)) {
    const lines = block.split("\n");
    const path = lines.find((l) => l.startsWith("worktree "))?.slice(9);
    if (!path || lines.some((l) => l === "bare" || l.startsWith("prunable"))) continue;
    const branch = lines.find((l) => l.startsWith("branch "))?.slice(7).replace(/^refs\/heads\//, "") ?? null;
    out.push({ path, branch, main: out.length === 0, at: branch ? (when.get(branch) ?? 0) : 0 });
  }
  return out.sort((a, b) => b.main - a.main || b.at - a.at);
}

// Where a new checkout goes, as herdr's new-worktree.sh decides it: in the folder the repo's
// worktrees mostly are, else beside the main checkout as ../<repo>-<branch's last part>.
async function checkoutPath(repo, branch, on) {
  const name = branch.split("/").pop();
  const besideRepo = dirname(repo.main);
  const linked = (await checkouts(repo, on)).filter((c) => !c.main);
  const parent = mostCommon(linked.map((c) => dirname(c.path))) ?? besideRepo;
  return parent === besideRepo ? `${parent}/${repo.name}-${name}` : `${parent}/${name}`;
}

function dirname(path) {
  return path.slice(0, path.lastIndexOf("/"));
}

function mostCommon(values) {
  const counts = new Map();
  for (const value of values) counts.set(value, (counts.get(value) ?? 0) + 1);
  return [...counts].sort((a, b) => b[1] - a[1])[0]?.[0] ?? null;
}

// The repo's worktree setup, kept where Paseo reads it (paseo.json's worktree.setup), or null.
async function worktreeSetup(main, on) {
  const r = await exec("cat", [`${main}/paseo.json`], { on });
  if (r.code !== 0) return null;
  try {
    return JSON.parse(r.stdout).worktree?.setup || null;
  } catch {
    return null;
  }
}

// The new space's first terminal runs the setup in a login shell (for its PATH), then what it
// would have run: the given program, else a shell. A failed setup stays readable above it.
function afterSetup(setup, argv) {
  if (!setup) return argv;
  const then = argv ? argv.map(shellQuote).join(" ") : '"$SHELL" -l';
  return ["/bin/sh", "-c", 'exec "${SHELL:-/bin/zsh}" -lic "$1"', "sh", `${setup}; exec ${then}`];
}

// space.new reads a missing or null machine as the focused space's, so this computer is "".
export function spaceMachine(on) {
  return on ?? "";
}

function shellQuote(word) {
  return `'${word.replace(/'/g, "'\\''")}'`;
}

export async function git(cwd, args, on, timeout) {
  const r = await exec("git", args, { cwd, on, ...(timeout === undefined ? {} : { timeout }) });
  return { ok: r.code === 0, out: (r.stdout ?? "").trim(), err: (r.stderr ?? r.stdout ?? "").trim() };
}

// The repo a folder belongs to: its main checkout and name, and whether
// the folder is itself a linked worktree. null outside git.
export async function repoOf(folder, on) {
  const top = await git(folder, ["rev-parse", "--show-toplevel"], on);
  const common = await git(folder, ["rev-parse", "--path-format=absolute", "--git-common-dir"], on);
  if (!top.ok || !common.ok) return null;
  const main = common.out.endsWith("/.git") ? common.out.slice(0, -5) : common.out;
  return { top: top.out, main, name: main.split("/").pop(), linked: main !== top.out };
}
