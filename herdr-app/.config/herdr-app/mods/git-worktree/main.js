// Worktree dialog: { space, action: "new" | "open" | "remove" } or
// { folder, machine } for a repo without a space; optional { branch, tab, argv }.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, InputState, Input, Scrollbar } from "gpui-base";
import { run, props, closeOverlay, theme, spaces, panes, terminals, exec, home, checking, notify } from "herdr";
import { checkouts, git, repoOf, spaceMachine, createWorktree } from "./create.js";

// Where a space is now: its first terminal's live folder, else where it was made.
function place(s, all = panes()) {
  if (!s) return null;
  const tabs = new Set((s.tabs ?? []).map((c) => c.id));
  return all.find((p) => tabs.has(p.tab) && p.cwd)?.cwd || s.folder || null;
}

// Home as ~ (git says C:/Users/x where Windows says C:\Users\x).
const tilde = (path, userHome) => {
  const [p, h] = [path, userHome].map((s) => s.replace(/\\/g, "/"));
  return p.startsWith(h) ? `~${p.slice(h.length)}` : path;
};
const ago = (s) => {
  const d = Date.now() / 1000 - s;
  return d < 3600 ? `${Math.max(1, Math.round(d / 60))}m` : d < 86400 ? `${Math.round(d / 3600)}h` : d < 86400 * 60 ? `${Math.round(d / 86400)}d` : `${Math.round(d / 86400 / 30)}mo`;
};

// The space showing a checkout: its first terminal is in it (the deepest checkout wins).
function spaceOf(path, all, on, spaceList, paneList) {
  const inside = (p, dir) => p === dir || p.startsWith(dir + "/");
  return spaceList.find((s) => (s.machine ?? null) === (on ?? null) && (() => {
    const at = place(s, paneList)?.replace(/\\/g, "/");
    if (!at || !inside(at, path)) return false;
    return !all.some((c) => c.path !== path && c.path.length > path.length && inside(at, c.path));
  })());
}

// What removing a worktree does to its branch, as herdr's close dialog does it: the local branch
// goes once every commit on it is on a remote, the remote one too once its pull request merged.
// null for a detached checkout.
async function branchFate(repo, on) {
  const head = await git(repo.top, ["symbolic-ref", "--short", "-q", "HEAD"], on);
  if (!head.ok || !head.out) return null;
  const name = head.out;
  const unpushed = await git(repo.top, ["rev-list", "--count", name, "--not", "--remotes"], on);
  const remote = (await git(repo.main, ["config", "--get", `branch.${name}.remote`], on)).out || "origin";
  const merge = (await git(repo.main, ["config", "--get", `branch.${name}.merge`], on)).out || `refs/heads/${name}`;
  const remoteBranch = merge.replace(/^refs\/heads\//, "");
  const onRemote = (await git(repo.main, ["show-ref", "--verify", "--quiet", `refs/remotes/${remote}/${remoteBranch}`], on)).ok;
  const pr = await exec("gh", ["pr", "view", name, "--json", "number,url,state"], { cwd: repo.main, on });
  const pullRequest = pr.code === 0 ? JSON.parse(pr.stdout) : null;
  return {
    name,
    unpushed: Number(unpushed.out) || 0,
    remote: onRemote ? { name: remote, branch: remoteBranch } : null,
    merged: pullRequest?.state === "MERGED",
    pullRequest,
  };
}

// What removing the worktree touches, a row each: its folder, its branch here and on the remote,
// and what would be lost. Everything is deleted unless the row says otherwise. A row is
// { icon, label, value, note, tone, tag }: `note` an exception (keep, lost) in `tone`, `tag` the
// pull request in its state's colour ({ text, tone }), or null.
function removalRows(folder, fate, dirty, unpushed) {
  const rows = [{ icon: "worktree", label: "Folder", value: folder, note: "", tone: "muted", tag: null }];
  if (fate) rows.push(branchRow(fate));
  if (fate?.remote) rows.push(remoteRow(fate));
  if (dirty) rows.push({ icon: "need", label: "Changes", value: "uncommitted", note: "lost", tone: "blocked", tag: null });
  if (unpushed.length > 0) rows.push({ icon: "need", label: "Submodule", value: unpushed.join(", "), note: "lost", tone: "blocked", tag: null });
  return rows;
}

// As deleteBranch does it: kept while a commit is on no remote.
function branchRow(fate) {
  const row = { icon: "branch", label: "Branch", value: fate.name, tag: null };
  if (fate.unpushed === 0) return { ...row, note: "", tone: "muted" };
  return { ...row, note: `keep · ${fate.unpushed} unpushed`, tone: "ansi3" };
}

// The remote branch goes once its pull request merged: merged purple, open green, as the hub.
function remoteRow(fate) {
  const row = { icon: "server", label: "Remote", value: `${fate.remote.name}/${fate.remote.branch}` };
  const tag = fate.pullRequest ? { text: `#${fate.pullRequest.number}`, tone: fate.merged ? "ansi4" : "done" } : null;
  if (fate.unpushed === 0 && fate.merged) return { ...row, note: "", tone: "muted", tag };
  return { ...row, note: "keep", tone: "done", tag };
}

// A removal row: the Linear mod's icon and what it is, the name, then its pull request and what
// happens to it when that isn't deletion.
function removalRow(t, row) {
  return h_flex().gap(10).items_center()
    .child(svg(`mods/linear/icons/${row.icon}.svg`).flex_none().size(ROW_ICON).text_color(t[row.tone] ?? t.muted))
    .child(div().flex_none().w(ROW_LABEL_W).text_color(t.dim).child(row.label))
    .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(row.value))
    .when(Boolean(row.tag), (el) => el.child(div().flex_none().text_size(12).font_semibold().text_color(t[row.tag.tone]).child(row.tag.text)))
    .when(Boolean(row.note), (el) => el.child(div().flex_none().text_size(12).font_semibold().text_color(t[row.tone]).child(row.note)));
}

// The tree sidebar's flat braille spinner (mods/tree), so loading looks the same everywhere.
// Mods can't share files, so each one that shows loading keeps a copy.
const SPINNER_FRAMES = ["⣤⣀⣀", "⣀⣤⣀", "⣀⣀⣤", "⣀⣤⣀"];
const SPINNER_MS = 220;

function spinner(t) {
  return div().flex_none().text_color(t.working).frames(SPINNER_FRAMES, SPINNER_MS);
}

// A key's button: what it does, then its key; `danger` for what can't be undone.
function keyButton(t, id, label, key, kind, onClick) {
  const look = { danger: [t.blocked, t.background], primary: [t.accent, t.background], plain: [t.raised ?? t.hover, t.foreground] }[kind];
  return h_flex().id(id).h(30).px(12).gap(8).items_center().rounded(6).cursor_pointer().bg(look[0]).text_color(look[1]).text_size(13)
    .on_click((_e, cx) => onClick(cx))
    .child(div().font_semibold().child(label))
    .child(div().text_size(11.5).opacity(0.75).child(key));
}

const ROW_ICON = 18;
const ROW_LABEL_W = 70;

async function deleteBranch(repo, fate, on) {
  if (!fate || fate.unpushed > 0) return "";
  // -D: a squash-merged branch never counts as merged to git; its commits are on the remote.
  const local = await git(repo.main, ["branch", "-D", fate.name], on);
  if (!local.ok) return local.err || `git could not delete ${fate.name}.`;
  if (!fate.remote || !fate.merged) return "";
  const pushed = await git(repo.main, ["push", fate.remote.name, "--delete", fate.remote.branch], on, 60_000);
  if (pushed.ok || alreadyDeleted(pushed)) return "";
  return pushed.err || `git could not delete ${fate.remote.name}/${fate.remote.branch}.`;
}

// GitHub deletes a merged pull request's branch itself; git then reports the delete as failed.
function alreadyDeleted(pushed) {
  return pushed.err.includes("remote ref does not exist");
}

// The removal itself, once the dialog is gone: its space closes, and a toast says how it went.
async function removeWorktree(job, cx) {
  // Terminals first: a shell sitting in the folder keeps it busy on Windows.
  run("space.close", { id: job.space, confirmed: true });
  let failed;
  try { failed = await programsStopped(job.terminals, cx) ? await removeCheckout(job) : STILL_RUNNING; }
  catch (error) { failed = String(error); }
  if (failed) notify({ title: "Worktree not deleted", body: failed, level: "error" });
  else notify({ title: "Worktree deleted", body: job.fate?.name ?? job.repo.top, level: "success" });
}

const STOP_WAIT_MS = 10_000;
const STILL_RUNNING = "The space's programs hadn't stopped after 10 seconds, so the worktree was kept.";

// The terminals a space shows, read before it closes.
function terminalsOf(space) {
  const tabs = new Set((space.tabs ?? []).map((tab) => tab.id));
  return panes().filter((p) => p.terminal && tabs.has(p.tab)).map((p) => p.terminal);
}

// Closing a space only queues the kills; a dev server still writing would leave a half-deleted
// checkout (herdr #1430). False if they're still live after STOP_WAIT_MS.
async function programsStopped(addresses, cx) {
  const deadline = Date.now() + STOP_WAIT_MS;
  while (terminals().some((t) => t.state === "live" && addresses.includes(t.address))) {
    if (Date.now() >= deadline) return false;
    await cx.sleep(50);
  }
  return true;
}

// The reason `git worktree lock` gave this worktree: null when unlocked, "" when locked without one.
async function lockOf(repo, on) {
  const list = await git(repo.main, ["-c", "core.quotePath=false", "worktree", "list", "--porcelain"], on);
  if (!list.ok) throw new Error(list.err || "git worktree list failed.");
  const checkout = list.out.split(/\n\n+/).map((record) => record.split("\n")).find(([path]) => path === `worktree ${repo.top}`);
  const lock = checkout?.find((field) => field === "locked" || field.startsWith("locked "));
  return lock === undefined ? null : lock.slice("locked ".length);
}

// Why git won't remove this worktree, or "". A Claude session's lock doesn't count: closing the
// space ends that session, and removeCheckout releases its lock once it has.
function lockRefusal(reason) {
  if (reason === null || claudeSessionPid(reason)) return "";
  return reason ? `This worktree is locked: ${reason}` : "This worktree is locked.";
}

// Claude Code locks a worktree it made while its session runs, with this reason. The pid, or null.
function claudeSessionPid(reason) {
  return /^claude session .* \(pid (\d+) start \d+\)$/.exec(reason)?.[1] ?? null;
}

// A killed Claude session leaves its lock behind; one whose process is gone is released.
async function releaseEndedSessionLock(repo, on) {
  const pid = claudeSessionPid(await lockOf(repo, on) ?? "");
  if (!pid) return "";
  if (await processRuns(pid, on)) return `A Claude session elsewhere still uses this worktree (pid ${pid}).`;
  const r = await git(repo.main, ["worktree", "unlock", repo.top], on);
  return r.ok ? "" : r.err || "git worktree unlock failed.";
}

async function processRuns(pid, on) {
  return (await exec("ps", ["-p", pid], { on })).code === 0;
}

async function removeCheckout(job) {
  const locked = await releaseEndedSessionLock(job.repo, job.on);
  if (locked) return locked;
  const r = await git(job.repo.main, ["worktree", "remove", ...(job.force ? ["--force"] : []), job.repo.top], job.on, 600_000);
  if (!r.ok) return r.err || "git worktree remove failed.";
  return deleteBranch(job.repo, job.fate, job.on);
}

// The submodule repos git keeps for a checkout (nested ones too, checked out
// or not): { name, dir, pinned }. `config` is the args that read its
// .gitmodules; `pinned` is the commit its parent records ("" if none).
async function modules(gitDir, config, on, out = [], parent = "") {
  const keys = await git(gitDir, ["--git-dir", gitDir, "config", ...config, "-z", "--get-regexp", "^submodule\\..*\\.path$"], on);
  if (!keys.ok) return out; // no .gitmodules, or no submodules in it
  // -z: "key\nvalue" records ended by NUL, so names and paths may hold spaces.
  for (const record of keys.out.split("\0").filter(Boolean)) {
    const at = record.indexOf("\n");
    const name = record.slice("submodule.".length, at - ".path".length);
    const dir = `${gitDir}/modules/${name}`;
    if (!(await git(gitDir, ["--git-dir", dir, "rev-parse", "--git-dir"], on)).ok) continue; // never checked out
    const pinned = await git(gitDir, ["--git-dir", gitDir, "rev-parse", `HEAD:${record.slice(at + 1)}`], on);
    // Names are only unique within their parent: nested ones carry its name.
    out.push({ name: parent + name, dir, pinned: pinned.ok ? pinned.out : "" });
    if ((await git(gitDir, ["--git-dir", dir, "cat-file", "-e", "HEAD:.gitmodules"], on)).ok) await modules(dir, ["--blob", "HEAD:.gitmodules"], on, out, `${parent + name}/`);
  }
  return out;
}

// The worktree's submodules, and the names of those with commits that exist
// nowhere else: not on a remote, and not the commit the parent pins (git
// fetches that by hash, so it is often on no remote branch here).
async function submodules(top, on) {
  const gitDir = await git(top, ["rev-parse", "--absolute-git-dir"], on);
  if (!gitDir.ok) throw new Error(gitDir.err || "git rev-parse failed.");
  const mods = await modules(gitDir.out, ["--file", `${top}/.gitmodules`], on);
  const unpushed = [];
  for (const m of mods) {
    const local = await git(gitDir.out, ["--git-dir", m.dir, "rev-list", "-n1", "--all", "--not", "--remotes", ...(m.pinned ? [m.pinned] : [])], on);
    if (!local.ok) throw new Error(local.err || `Couldn't check submodule ${m.name}.`);
    if (local.out) unpushed.push(m.name);
  }
  return { mods, unpushed };
}

export default class Worktree extends View {
  init(_props, cx) {
    this.on = this.space()?.machine;
    this.userHome = this.on ? null : home();
    this.opening = props()?.action === "open";
    this.text = props()?.branch ?? "";
    this.list = undefined; // open: the checkouts, once read
    this.at = 0;
    this.input = InputState.new({ value: this.text, placeholder: this.opening ? "filter worktrees" : "branch name" });
    this.input.on("change", (_e, cx) => { this.text = this.input.value(); this.error = ""; this.at = 0; cx.notify(); });
    this.input.on("submit", (_e, cx) => this.go(cx));
    this.inputFocused = true;
    this.input.on("focus", (_e, cx) => { this.inputFocused = true; cx.notify(); });
    this.input.on("blur", (_e, cx) => { this.inputFocused = false; cx.notify(); });
    if (props()?.action !== "remove") {
      this.input.focus();
      cx.timer.after(600, () => this.input.focus());
    }
    this.busy = false;
    this.error = "";
    this.repo = undefined; // undefined: looking, null: not in git
    this.dirty = false;
    this.unpushed = [];
    this.branch = null;
    this.handle = cx.focus_handle();
    if (props()?.action === "remove") this.handle.focus();
    if (checking()) return; // a check loads the dialog once; git would run for real
    cx.spawn(async (cx) => {
      try {
        if (this.on) {
          let result;
          try { result = await exec("sh", ["-c", 'printf %s "$HOME"'], { on: this.on }); } catch {}
          if (!result || result.code !== 0 || !result.stdout.trim()) result = await exec("powershell.exe", ["-NoProfile", "-Command", "[Console]::Write($HOME)"], { on: this.on });
          if (result.code !== 0 || !result.stdout.trim()) throw new Error("Could not find the remote home folder.");
          this.userHome = result.stdout.trim().replace(/\\/g, "/");
        }
        this.folder = props()?.folder || place(this.space()) || this.userHome;
        // The repo is set last: Enter does nothing until the warnings it consents to are known.
        const repo = await repoOf(this.folder, this.on);
        if (repo && props().action === "remove") {
          this.dirty = (await git(repo.top, ["--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain"], this.on)).out !== "";
          this.unpushed = (await submodules(repo.top, this.on)).unpushed;
          this.branch = await branchFate(repo, this.on);
        }
        if (repo && this.opening) this.list = await checkouts(repo, this.on);
        this.repo = repo;
        cx.notify();
        if (props().branch) await this.work(cx);
      } catch (error) { this.repo = null; this.error = String(error); cx.notify(); }
    });
  }

  space() {
    const p = props() ?? {};
    return spaces().find((s) => s.id === p.space) ?? (p.folder ? { folder: p.folder, machine: p.machine ?? null, name: "" } : undefined);
  }

  close() {
    closeOverlay(props().overlay);
  }

  go(cx) {
    if (this.busy || !this.repo) return;
    cx.spawn(async (cx) => this.work(cx));
  }

  async work(cx) {
    if (this.busy || !this.repo) return;
    this.busy = true;
    this.error = "";
    cx.notify();
    try { this.error = props().action === "remove" ? await this.remove(cx) : await this.create(); }
    catch (error) { this.error = String(error); }
    this.busy = false;
    if (!this.error) this.close();
    cx.notify();
  }

  async create() {
    const branch = this.text.trim();
    if (!branch) return "Type a branch name.";
    const p = props();
    return createWorktree(this.repo, branch, p.tab, p.argv, this.on);
  }

  shown() {
    const f = this.text.trim().toLowerCase();
    return (this.list ?? []).filter((c) => !f || `${c.branch ?? ""} ${c.path}`.toLowerCase().includes(f));
  }

  open(c) {
    if (!c) return;
    this.close();
    const s = spaceOf(c.path, this.list, this.on, spaces(), panes());
    if (s) run("space.select", { id: s.id });
    else run("space.new", { folder: c.path, machine: spaceMachine(this.on) });
  }

  // Checks nothing new is at risk, then leaves the removal to a task that outlives the dialog.
  async remove(cx) {
    const s = this.space();
    const status = await git(this.repo.top, ["--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain"], this.on);
    if (!status.ok) return status.err || "git status failed.";
    // git refuses a worktree with submodules unless forced, because their
    // history goes with it. The popup already showed what's at risk; only
    // risk that appeared since it opened gets one more warning.
    const { mods, unpushed } = await submodules(this.repo.top, this.on);
    const changed = (status.out && !this.dirty) || unpushed.some((name) => !this.unpushed.includes(name));
    this.dirty ||= status.out !== "";
    this.unpushed = [...new Set([...this.unpushed, ...unpushed])];
    if (changed) return "It changed since this opened. Enter again removes it anyway.";
    const locked = lockRefusal(await lockOf(this.repo, this.on));
    if (locked) return locked;
    const job = { space: s.id, terminals: terminalsOf(s), repo: this.repo, fate: this.branch, on: this.on, force: this.dirty || mods.length > 0 };
    cx.spawn((cx) => removeWorktree(job, cx), { owner: null });
    return "";
  }

  key(e, cx) {
    if (e.key === "escape") return this.close();
    if (this.opening) {
      const n = this.shown().length;
      if (e.key === "enter") this.open(this.shown()[this.at]);
      else if ((e.key === "down" || e.key === "up") && n) this.at = (this.at + (e.key === "down" ? 1 : n - 1)) % n;
      else return;
      cx.stop_propagation();
      return cx.notify();
    }
    if (e.key === "enter" && props()?.action === "remove") return this.go(cx);
  }

  renderOpen(t) {
    const r = this.repo;
    const rows = this.shown();
    const all = this.list ?? [];
    const spaceList = spaces();
    const paneList = panes();
    const row = (c, i) => {
      const on = i === this.at;
      const there = spaceOf(c.path, all, this.on, spaceList, paneList);
      return v_flex()
        .id(`wt-${i}`)
        .flex_none()
        .h(44)
        .px(10)
        .justify_center()
        .rounded(7)
        .cursor_pointer()
        .when(on, (el) => el.bg(t.selected))
        .when(!on, (el) => el.hover((s) => s.bg(t.hover)))
        .on_click(() => this.open(c))
        .child(
          h_flex()
            .gap(8)
            .items_center()
            .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(c.branch ?? "detached"))
            .when(c.main, (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child("main checkout")))
            .when(Boolean(there), (el) => el.child(div().flex_none().text_size(11).text_color(t.accent).child("open")))
            .when(!there && c.at > 0, (el) => el.child(div().flex_none().text_size(11).text_color(t.dim).child(ago(c.at)))),
        )
        .child(div().truncate().text_size(11.5).text_color(t.dim).child(tilde(c.path, this.userHome ?? "")));
    };
    const count = rows.length === all.length ? `${all.length} checkouts` : `${rows.length}/${all.length} checkouts`;
    return v_flex()
      .id("worktree")
      .track_focus(this.handle)
      .on_key_down((e, cx) => this.key(e, cx))
      .size_full()
      .p(16)
      .gap(10)
      .bg(t.popover)
      .text_size(13)
      .child(h_flex().child(div().flex_1().font_semibold().text_color(t.foreground).child(`Open worktree${r ? ` of ${r.name}` : ""}`)).child(div().text_size(11).text_color(t.dim).child(r ? count : "")))
      .when(r === undefined || (r && this.list === undefined), (el) => el.child(div().text_color(t.muted).child("\u2026")))
      .when(r === null, (el) => el.child(div().text_color(t.muted).child(`${this.folder ? tilde(this.folder, this.userHome ?? "") : "This folder"} is not in a git repository.`)))
      .when(Boolean(r && this.list), (el) =>
        el
          .child(Input.new(this.input).h(32).px(10).items_center().rounded(6).border(1).border_color(this.inputFocused ? t.accent : t.input).bg(t.background).text_color(t.foreground))
          .child(
            div()
              .relative()
              .flex_1()
              .min_h(0)
              .child(
                v_flex()
                  .id("wt-list")
                  .size_full()
                  .overflow_y_scroll()
                  .children(rows.map(row))
                  .when(rows.length === 0, (el) => el.child(div().p(10).text_color(t.dim).child("No matching worktrees."))),
              )
              .child(Scrollbar.vertical("wt-list").absolute().inset_0()),
          ),
      )
      .child(h_flex().justify_end().text_size(11).text_color(t.dim).child("\u2191\u2193 choose \u00b7 \u21b5 open \u00b7 esc close"));
  }

  render(cx) {
    const t = theme();
    if (this.opening) return this.renderOpen(t);
    const remove = props()?.action === "remove";
    const s = this.space();
    const r = this.repo;
    const title = remove ? "Delete this worktree?" : `New worktree${r ? ` of ${r.name}` : ""}`;
    const detail =
      r === undefined
        ? "…"
        : r === null
          ? `${this.folder ? tilde(this.folder, this.userHome) : "This folder"} is not in a git repository.`
          : remove
            ? !r.linked
              ? "This is the repository's main checkout, not a worktree."
              : "Closes its space and deletes:"
            : `A new space on a checkout beside ${r.name}'s other worktrees. A branch that exists is checked out; a new one starts from here.`;
    const blocked = !r || (remove && !r.linked);
    return v_flex()
      .id("worktree")
      .track_focus(this.handle)
      .on_key_down((e, cx) => this.key(e, cx))
      .size_full()
      .p(16)
      .gap(10)
      .bg(t.popover)
      .text_size(13)
      .child(div().font_semibold().text_color(t.foreground).child(title))
      .child(r === undefined ? h_flex().gap(8).items_center().text_color(t.muted).child(spinner(t)).child("Checking…") : div().text_color(t.muted).child(detail))
      .when(remove && Boolean(r?.linked), (el) => el.child(v_flex().gap(10).pt(2)
        .children(removalRows(tilde(r.top, this.userHome), this.branch, this.dirty, this.unpushed).map((row) => removalRow(t, row)))))
      .when(!remove && !blocked, (el) =>
        el.child(
          Input.new(this.input)
            .h(32)
            .px(10)
            .items_center()
            .rounded(6)
            .border(1)
            .border_color(this.inputFocused ? t.accent : t.input)
            .bg(t.background)
            .text_color(t.foreground),
        ),
      )
      .when(Boolean(this.error), (el) => el.child(div().text_color(t.blocked).child(this.error)))
      .child(div().flex_1())
      .child(this.footer(t, remove, blocked));
  }

  // Working, else the buttons: cancel (or close, when there is nothing to do) and what Enter does.
  footer(t, remove, blocked) {
    if (this.busy) return h_flex().justify_end().gap(8).items_center().text_color(t.muted).child(spinner(t)).child(remove ? "Deleting…" : "Creating…");
    return h_flex().justify_end().gap(8)
      .child(keyButton(t, "wt-cancel", blocked ? "Close" : "Cancel", "esc", "plain", () => this.close()))
      .when(!blocked, (el) => el.child(remove
        ? keyButton(t, "wt-go", "Delete", "↵", "danger", (cx) => this.go(cx))
        : keyButton(t, "wt-go", "Create", "↵", "primary", (cx) => this.go(cx))));
  }
}
