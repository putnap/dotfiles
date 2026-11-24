// A branch's worktree as a space: the checkout that already has the branch, else a new one made
// the git-worktree mod's way (create.js: its paths, its setup), with no dialog. `where` is
// { space, folder }: the repo to make it in, and the space whose machine it is on.

import { exec, focused, spaces, panes, run, openOverlay } from "herdr";
import { repoOf, createWorktree } from "./create.js";

// git-worktree's removal dialog: a row for each thing removing the worktree touches.
const REMOVE_DIALOG = { width: 760, height: 320 };

// `tab` names the new space's first tab; `argv` is what it runs (an agent with its prompt),
// null for a shell. Resolves with what the hub should say on leaving, if anything.
export async function openWorktree(where, branch, tab, argv) {
  const machine = machineOf(where);
  const checkouts = await listCheckouts(where.folder, machine);
  const existing = checkouts.find((c) => c.branch === branch);
  if (existing) return showCheckout(existing.path, machine, argv);
  const failed = await createWorktree(await repoOf(where.folder, machine), branch, tab, argv, machine);
  if (failed) throw new Error(failed);
  return "";
}

// The git-worktree mod's dialog to remove a space's worktree: it says what would be lost and
// waits for Enter.
export function offerRemoval(spaceId) {
  openOverlay({ mod: "git-worktree", kind: "dialog", ...REMOVE_DIALOG, props: { space: spaceId, action: "remove" } });
}

// The terminal the hub was opened over: its space and folder; the shown space's when the app
// reports no terminal under an overlay.
export function whereYouAre() {
  const here = focused();
  if (here?.cwd) return { space: here.space, folder: here.cwd };
  const space = spaces().find((s) => s.active);
  if (!space) throw new Error("no terminal or space to take the repo from");
  return { space: space.id, folder: placeOf(space) };
}

// The machine `where` is on; null for this computer.
export function machineOf(where) {
  return spaces().find((s) => s.id === where.space)?.machine ?? null;
}

// A checkout of a GitHub repo ("owner/name"), found by its origin: where you are when it is
// one, so the worktree lands on that machine; else the first open space in one.
export async function whereRepoIs(repoWithOwner) {
  const places = [whereYouAre(), ...spaces().map((space) => ({ space: space.id, folder: placeOf(space) }))];
  for (const where of places) {
    if (await isCheckoutOf(where, repoWithOwner)) return where;
  }
  throw new Error(`no open space is in a checkout of ${repoWithOwner}`);
}

// A pushed branch as a local one, so its worktree has what was pushed and not a new branch
// off HEAD. A branch that is checked out can't be fetched into, and doesn't need to be.
export async function fetchBranch(where, branch) {
  const machine = machineOf(where);
  await exec("git", ["fetch", "origin", `${branch}:${branch}`], { cwd: where.folder, on: machine, timeout: 120000 });
  const has = await exec("git", ["show-ref", "--verify", "--quiet", `refs/heads/${branch}`], { cwd: where.folder, on: machine });
  if (has.code !== 0) throw new Error(`couldn't fetch ${branch} from origin`);
}

// git@github.com:owner/name.git and https://github.com/owner/name both name "owner/name".
export function originIs(origin, repoWithOwner) {
  const path = origin.toLowerCase().replace(/\.git$/, "");
  const repo = repoWithOwner.toLowerCase();
  return path.endsWith(`/${repo}`) || path.endsWith(`:${repo}`);
}

export function parseCheckouts(porcelain) {
  return porcelain.split(/\n\n+/).filter(Boolean).map((block) => {
    const lines = block.split("\n");
    const path = lines.find((l) => l.startsWith("worktree "))?.slice("worktree ".length);
    const branch = lines.find((l) => l.startsWith("branch "))?.slice("branch refs/heads/".length) ?? null;
    return { path, branch };
  });
}

async function isCheckoutOf(where, repoWithOwner) {
  const r = await exec("git", ["config", "--get", "remote.origin.url"], { cwd: where.folder, on: machineOf(where) }).catch(() => null);
  return r?.code === 0 && originIs(r.stdout.trim(), repoWithOwner);
}

// Every checkout of the repo `folder` is in: { path, branch }.
async function listCheckouts(folder, machine) {
  const r = await exec("git", ["worktree", "list", "--porcelain"], { cwd: folder, on: machine });
  if (r.code !== 0) throw new Error(`${folder} is not in a git repo`);
  return parseCheckouts(r.stdout);
}

// The space already in the checkout, else a new one there.
function showCheckout(path, machine, argv) {
  const space = spaces().find((s) => (s.machine ?? null) === machine && isInside(placeOf(s), path));
  if (space) {
    run("space.select", { id: space.id });
    return argv ? "Its worktree already has a space, so no agent was started there." : "";
  }
  run("space.new", { folder: path, machine: spaceMachine(machine), argv: argv ?? undefined });
  return "";
}

// space.new reads a missing or null machine as the focused space's, so this computer is "".
function spaceMachine(machine) {
  return machine ?? "";
}

// Where a space is now: its first terminal's live folder, else where it was made.
function placeOf(space) {
  const tabs = new Set((space.tabs ?? []).map((t) => t.id));
  return panes().find((p) => tabs.has(p.tab) && p.cwd)?.cwd ?? space.folder ?? "";
}

function isInside(folder, root) {
  return folder === root || folder.startsWith(`${root}/`);
}
