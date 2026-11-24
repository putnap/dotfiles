// The context pane: the Linear issue of the branch its tab is on, with that branch's pull
// request on top (checks, review, the bots' findings), kept current. It sits beside an agent:
// `pane.split {direction, mod: "linear-hub", props: {context: true}}`, bound to ctrl-shift-l.

import { v_flex } from "gpui-base";
import { theme, panes, focused, run, nextCommand, window } from "herdr";
import { SignedOut } from "./auth.js";
import { issueIdOnBranch } from "./linear.js";
import { readWholeIssue } from "./context.js";
import { pullRequestOnBranch } from "./reviews.js";
import { contextDocument } from "./documents.js";
import { keyName, readKey, NO_KEYS } from "./keys.js";
import { Scroller } from "./scroller.js";
import * as draw from "./draw.js";

const MOD = "linear-hub";
const REFRESH_MS = 60000;
const NOTHING = { issue: null, pullRequest: null, problem: null };

export class ContextPane {
  init(cx) {
    this.tab = ownTab();
    this.branch = null; // the branch what is shown belongs to
    this.shown = null; // { issue, pullRequest, problem } once read; null while it is read first
    this.scroller = new Scroller();
    this.waiting = NO_KEYS; // a count or a g still being typed
    this.keys = cx.focus_handle();
    this.listenForFocus(cx);
    cx.timer.every(REFRESH_MS, (cx) => windowShown() && this.load(cx));
  }

  // The app says "focus" when pane.go lands here (mod.json's focusable).
  listenForFocus(cx) {
    cx.spawn(async () => {
      for (;;) if ((await nextCommand()) === "focus") this.keys.focus();
    });
  }

  // ── following the branch ───────────────────────────────────────────────

  branchNow() {
    return panes().find((p) => p.tab === this.tab && p.branch)?.branch ?? null;
  }

  // The tab's terminals moved to another branch: what was shown no longer belongs.
  follow(branch, cx) {
    this.branch = branch;
    this.shown = null;
    this.scroller.reset();
    this.load(cx);
  }

  load(cx) {
    const branch = this.branch;
    if (!branch) return;
    cx.spawn(async (cx) => {
      const read = await readBranch(branch);
      if (branch !== this.branch) return; // the tab moved on while this was read
      this.shown = read;
      cx.notify();
    });
  }

  // ── keys ───────────────────────────────────────────────────────────────

  keyDown(event, cx) {
    const { waiting, action, count } = readKey("pane", keyName(event), this.waiting);
    this.waiting = waiting;
    if (!action && waiting === NO_KEYS) return;
    if (action) ACTIONS[action](this, cx, count);
    cx.stop_propagation();
    cx.notify();
  }

  blockCount() {
    return this.document()?.blocks.length ?? 0;
  }

  open(url, cx) {
    if (url) cx.open_url(url);
  }

  // Closes this pane, and only this one: without its id the app would close the focused pane.
  close() {
    const own = panes().find((p) => p.mod === MOD && p.tab === this.tab);
    if (own) run("pane.close", { pane: own.pane });
  }

  // ── drawing ────────────────────────────────────────────────────────────

  // The branch's issue with its pull request on top; null when there is no issue to show.
  document() {
    return this.shown?.issue ? contextDocument(this.shown.issue, this.shown.pullRequest) : null;
  }

  render(cx) {
    const t = theme();
    const branch = this.branchNow();
    if (branch !== this.branch) this.follow(branch, cx);
    return v_flex().id("linear-context").size_full().p(12).bg(t.surface).text_size(13)
      .track_focus(this.keys)
      .on_mouse_down("left", () => this.keys.focus())
      .on_key_down((event, cx) => this.keyDown(event, cx))
      .child(this.body(t));
  }

  body(t) {
    const document = this.document();
    if (document) return draw.documentView(t, document, this.scroller.view(document.blocks.length), (url, cx) => this.open(url, cx));
    return draw.message(t, this.reason());
  }

  // Why there is no issue to show.
  reason() {
    if (!this.branch) return "This tab isn't on a branch.";
    if (!this.shown) return "Loading…";
    return this.shown.problem ?? `No Linear issue belongs to ${this.branch}.`;
  }
}

// What each key's action (keys.js, the pane's table) does; `count` is the number typed before.
const ACTIONS = {
  down: (pane, cx, count) => pane.scroller.to(pane.scroller.top + (count ?? 1), pane.blockCount()),
  up: (pane, cx, count) => pane.scroller.to(pane.scroller.top - (count ?? 1), pane.blockCount()),
  halfDown: (pane, cx, count) => pane.scroller.byPanes(0.5 * (count ?? 1), pane.blockCount()),
  halfUp: (pane, cx, count) => pane.scroller.byPanes(-0.5 * (count ?? 1), pane.blockCount()),
  pageDown: (pane, cx, count) => pane.scroller.byPanes(count ?? 1, pane.blockCount()),
  pageUp: (pane, cx, count) => pane.scroller.byPanes(-(count ?? 1), pane.blockCount()),
  top: (pane, cx, count) => pane.scroller.to(count ? count - 1 : 0, pane.blockCount()),
  bottom: (pane, cx, count) => pane.scroller.to(count ? count - 1 : Infinity, pane.blockCount()),
  browse: (pane, cx) => pane.open(pane.shown?.issue?.url, cx),
  pullRequest: (pane, cx) => pane.open(pane.shown?.pullRequest?.url, cx),
  refresh: (pane, cx) => pane.load(cx),
  close: (pane) => pane.close(),
};

// The issue and the pull request of a branch. It never throws: what went wrong is the problem.
async function readBranch(branch) {
  try {
    const [issueId, pullRequest] = await Promise.all([issueIdOnBranch(branch), pullRequestOnBranch(branch)]);
    return { issue: issueId ? await readWholeIssue(issueId) : null, pullRequest, problem: null };
  } catch (e) {
    return { ...NOTHING, problem: e instanceof SignedOut ? "Not connected to Linear: open the hub (⌘L) to sign in." : String(e.message ?? e) };
  }
}

// The tab this copy is in. panes() doesn't say which pane a mod's copy is, and a copy starts
// when its tab is first shown: so the focused tab's, when it has one of ours.
function ownTab() {
  const ours = panes().filter((p) => p.mod === MOD);
  const here = ours.find((p) => p.tab === focused()?.tab) ?? ours[0];
  return here?.tab ?? focused()?.tab ?? null;
}

// Timers keep running while the window is hidden (herdr 0.1.18); polling then only costs CPU.
function windowShown() {
  return window()?.visible !== false;
}
