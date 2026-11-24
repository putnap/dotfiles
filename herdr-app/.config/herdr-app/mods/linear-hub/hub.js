// Linear hub: your Linear issues and projects through Linear's saved views, the pull requests
// waiting on you, and your favorites, browsed with vim keys (`?` lists them). The chosen row
// is previewed beside the list; Enter on an issue reads it, `/` filters, `:` runs a command.
//
// This file joins the hub's parts: the model says what is shown (model.js), the key tables say
// what a key means (keys.js) and does (actions.js, operations.js, lookup.js), draw.js draws
// it, and the bottom line is prompt.js. What is left here: modes, reading in the background,
// and the frame.

import { div } from "gpui-kit";
import { v_flex, Scrollbar, v_virtual_list, VirtualListScrollHandle } from "gpui-base";
import { theme, props, closeOverlay, nextCommand, notify, panes, spaces, agents, focused, checking, window } from "herdr";
import { signIn, signOut, SignedOut } from "./auth.js";
import { TABS } from "./sources.js";
import { listEntries } from "./rows.js";
import { documentOf } from "./documents.js";
import { flightMarks, issueSituation, pullRequestSituation } from "./flight.js";
import { keyName, readKey, filterHelp, hintsFor, NO_KEYS, HELP } from "./keys.js";
import { Scroller } from "./scroller.js";
import { Model } from "./model.js";
import { Prompt } from "./prompt.js";
import { ACTIONS, COMMANDS } from "./actions.js";
import { postComment, sendToAgent } from "./operations.js";
import { confirmSearch, runCommand } from "./lookup.js";
import * as draw from "./draw.js";

const REFRESH_MS = 60000;
// A page of rows in the list: about what fits on screen.
const LIST_PAGE = 20;
// How long the cursor rests on a row before what there is to read about it is read, and how
// many rows past it are read with it, so their previews are there before the cursor is.
const REST_MS = 150;
const READ_AHEAD = 3;
const MODE_LABEL = { list: "NORMAL", reading: "READ", visual: "VISUAL", menu: "MENU", help: "HELP", working: "WORKING" };
const NO_NOTE = { text: "", failed: false };
// The modes whose screen / filters, so Esc clears that filter before it goes back.
const SEARCHED = new Set(["help", "list"]);

export class Hub {
  init(cx) {
    this.model = new Model();
    this.prompt = new Prompt(this.promptKinds(), () => this.searchText(), () => this.keys.focus(), (cx) => this.changed(cx));
    this.reading = false; // the moves scroll the chosen issue's document, not the list
    this.scroller = new Scroller(); // where the chosen row's document is scrolled to
    this.turnedTo = null; // the row that scroll belongs to
    this.cameFrom = focused() ?? {}; // the terminal the hub was opened over, and its agent
    this.commentOn = null; // the row a comment is being written on
    this.tellAbout = []; // the rows the agent is being told about
    this.lastMove = null; // { to, was }: the status the last move went to, and what it changed
    this.waiting = NO_KEYS; // a g or z still being typed
    this.menu = null; // { title, items: [{ label, status, current, run }], at }
    this.work = null; // { title, steps: [{ text, done }] }: what w is doing, shown until it ends
    this.help = false;
    this.helpFilter = "";
    this.connecting = false;
    this.note = NO_NOTE;
    this.keys = cx.focus_handle();
    this.listScroll = VirtualListScrollHandle.new();
    this.openWhereAsked();
    this.takeKeyboard(cx);
    this.listenForCommands(cx);
    if (checking()) return; // a check loads the hub once; the Keychain and gh would run for real
    this.refresh(cx);
    cx.timer.every(REFRESH_MS, (cx) => windowShown() && this.refresh(cx));
  }

  // What the bottom line can ask for, and what its text then does.
  promptKinds() {
    return {
      search: { label: "SEARCH", sign: "/", typed: (text) => this.setSearch(text), entered: (text, cx) => this.searchEntered(text, cx), cancelled: () => this.setSearch("") },
      command: { label: "COMMAND", sign: ":", entered: (text, cx) => runCommand(this, text, cx) },
      comment: { label: "COMMENT", sign: "comment:", entered: (text, cx) => postComment(this, text, cx) },
      tell: { label: "TO AGENT", sign: "tell the agent:", entered: (text, cx) => sendToAgent(this, text, cx) },
    };
  }

  // On the tab whoever opened the hub asked for (`props().tab`); else on the issue of the
  // branch you are on, when a list has it; else where it was left.
  openWhereAsked() {
    const asked = props()?.tab; // no props when the app loads the hub only to check it
    if (asked) this.model.selectTabNamed(asked);
    else this.model.openOn(branchYouAreOn());
  }

  // The overlay takes the keyboard back while it opens, so the hub asks again once it's up.
  takeKeyboard(cx) {
    this.keys.focus();
    cx.timer.after(300, () => this.keys.focus());
  }

  listenForCommands(cx) {
    cx.spawn(async (cx) => {
      for (;;) {
        const [name, value] = String(await nextCommand()).split(/:(.*)/s);
        const command = COMMANDS[name];
        if (command) command(this, cx, value);
        else this.fail(`linear-hub has no command ${name}`);
        this.changed(cx);
      }
    });
  }

  // ── keys ───────────────────────────────────────────────────────────────

  mode() {
    if (this.work) return "working";
    if (this.prompt.name) return "prompt";
    if (this.help) return "help";
    if (this.menu) return "menu";
    if (this.reading) return "reading";
    if (this.model.anchor !== null) return "visual";
    return "list";
  }

  // The keys shown on the bottom line: those of where the keyboard is that apply right now.
  hints() {
    return hintsFor(this.where(), this.situation());
  }

  // What is true of the chosen row and the hub, for the hints that only then apply (keys.js).
  situation() {
    const row = this.model.chosen();
    const issue = row?.issue ? issueSituation(row.issue, this.world()) : {};
    const pullRequest = row?.pullRequest ? pullRequestSituation(row.pullRequest, this.world()) : {};
    return {
      ...issue,
      ...pullRequest,
      fromAgent: Boolean(this.cameFrom.agent),
      hasMoved: this.lastMove !== null,
      previewShown: this.model.preview,
      filtered: Boolean(this.model.filter),
      drilled: this.model.drilled.length > 0,
    };
  }

  // Where the keyboard is, as HINTS names it: the open prompt, the mode, or in the list the
  // sign-in or the chosen row's kind.
  where() {
    if (this.prompt.name) return this.prompt.name;
    if (this.mode() !== "list") return this.mode();
    if (this.model.needsSignIn()) return "signIn";
    return this.model.chosen()?.kind ?? "empty";
  }

  keyDown(event, cx) {
    if (this.press(keyName(event), cx)) cx.stop_propagation();
  }

  // Answers whether the key meant something here; one the prompt should type didn't. While w
  // works every key waits (taken, so Esc doesn't close the hub under it).
  press(key, cx) {
    if (this.work) return true;
    this.note = NO_NOTE;
    const { waiting, action, digit } = readKey(this.mode(), key, this.waiting);
    this.waiting = waiting;
    if (action) ACTIONS[action](this, cx, digit);
    this.changed(cx);
    return action !== null || waiting !== NO_KEYS;
  }

  // Esc backs out one step: the prompt, the filter (the help's, or the list's), then whatever
  // `back` leaves.
  escape() {
    if (this.prompt.name) this.prompt.cancel();
    else if (this.searchText() && SEARCHED.has(this.mode())) this.setSearch("");
    else this.back();
  }

  // Out of the innermost thing: the help, a menu, a selection, an issue being read, a drilled
  // list, the hub.
  back() {
    if (this.help) this.closeHelp();
    else if (this.menu) this.menu = null;
    else if (this.model.anchor !== null) this.model.endSelection();
    else if (this.reading) this.reading = false;
    else if (!this.model.back()) this.close();
  }

  close() {
    closeOverlay(props().overlay);
  }

  openHelp() {
    this.help = true;
  }

  closeHelp() {
    this.help = false;
    this.helpFilter = "";
  }

  // ── searching ──────────────────────────────────────────────────────────

  // What / filters is what is on screen: the help's keys, else the list's rows.
  searchText() {
    return this.help ? this.helpFilter : this.model.filter;
  }

  setSearch(text) {
    if (this.help) this.helpFilter = text;
    else this.model.setFilter(text);
  }

  searchEntered(text, cx) {
    if (!this.help) confirmSearch(this, text, cx);
  }

  // ── moving ─────────────────────────────────────────────────────────────

  // Where whatever the moves move is: a menu's choice, the document being read, else the cursor.
  at() {
    if (this.menu) return this.menu.at;
    if (this.reading) return this.scroller.top;
    return this.model.cursor();
  }

  goTo(index) {
    if (this.menu) this.menu.at = clamp(index, this.menu.items.length);
    else if (this.reading) this.scroller.to(index, this.blockCount());
    else this.model.setCursor(index);
  }

  move(delta) {
    this.goTo(this.at() + delta);
  }

  read() {
    this.reading = true;
  }

  movePages(pages) {
    if (this.reading) this.scrollDocument(pages);
    else this.move(Math.round(pages * LIST_PAGE));
  }

  // The chosen row's document, scrolled by a share of its pane.
  scrollDocument(pages) {
    this.scroller.byPanes(pages, this.blockCount());
  }

  blockCount() {
    return this.document()?.blocks.length ?? 0;
  }

  // Asks before something that can't be taken back: Enter does it, Esc doesn't.
  confirm(question, label, run) {
    this.menu = { title: question, items: [{ label, status: null, current: false, run }], at: 0 };
  }

  choose(index, cx) {
    const item = this.menu.items[index];
    if (!item) return;
    this.menu = null;
    item.run(cx);
  }

  // ── keeping up with what is shown ──────────────────────────────────────

  // After anything that may have changed what is shown: read what isn't there yet, keep the
  // cursor in sight, let the bottom line show the filter, and draw.
  changed(cx) {
    for (const source of this.model.sources()) if (this.model.isUnread(source)) this.load(source, cx);
    this.prompt.rest();
    this.turnTo(this.model.chosen());
    this.readOnceRested(cx);
    this.followCursor();
    cx.notify();
  }

  // A newly chosen row starts its document at the top, its blocks not measured yet.
  turnTo(row) {
    if (row?.id === this.turnedTo) return;
    this.scroller.reset();
    this.turnedTo = row?.id ?? null;
    if (!row) this.reading = false;
  }

  // Once the cursor has rested on a row, what there is to read about it and the rows around
  // it is read, if documents are in view.
  readOnceRested(cx) {
    const rested = this.model.chosen()?.id;
    if (!this.model.preview && !this.reading) return;
    cx.timer.after(REST_MS, (cx) => {
      if (this.model.chosen()?.id !== rested) return;
      for (const row of this.model.unreadNear(READ_AHEAD)) this.readRow(row, cx);
    });
  }

  followCursor() {
    const rows = this.model.shown();
    const at = this.model.cursor();
    // The first row is shown with its heading.
    if (rows.length) this.listScroll.scroll_to_item(at === 0 ? 0 : listEntries(rows).rowAt[at]);
  }

  refresh(cx) {
    for (const source of this.model.sources()) this.load(source, cx);
    this.task(cx, () => this.model.loadViews());
    this.task(cx, () => this.model.loadRuns());
    const row = this.model.chosen();
    if (row && this.model.canRead(row)) this.readRow(row, cx);
  }

  // The list is marked as being read before this returns, so it isn't asked for twice.
  load(source, cx) {
    const read = this.model.load(source);
    cx.spawn(async (cx) => {
      await read;
      this.changed(cx);
    });
  }

  readRow(row, cx) {
    this.task(cx, () => this.model.readRow(row));
  }

  // Runs `work` off the key handler; what it throws lands on the status line.
  task(cx, work) {
    cx.spawn(async (cx) => {
      try {
        await work(cx);
      } catch (e) {
        this.work = null;
        if (e instanceof SignedOut) this.model.signedOut = true;
        else this.fail(String(e.message ?? e));
      }
      this.changed(cx);
    });
  }

  say(text) {
    this.note = { text, failed: false };
  }

  fail(text) {
    this.note = { text, failed: true };
  }

  openUrl(url, cx) {
    if (url) cx.open_url(url);
  }

  // The worktree's space is what you look at next; what happened on the way is said as a toast,
  // since the hub is gone.
  leaveFor(outcome) {
    if (outcome) notify({ title: "Linear", body: outcome });
    this.work = null;
    this.close();
  }

  // What w is about to do, shown instead of the list: its steps, each ticked off by stepDone.
  showWork(title, steps) {
    this.work = { title, steps: steps.map((text) => ({ text, done: false })) };
  }

  stepDone(cx) {
    this.work.steps.find((step) => !step.done).done = true;
    cx.notify();
  }

  // ── signing in ─────────────────────────────────────────────────────────

  connect(cx) {
    if (this.connecting) return;
    this.connecting = true;
    this.task(cx, async (cx) => {
      try {
        await signIn((url) => cx.open_url(url));
        this.model.signedOut = false;
        this.say("Connected to Linear.");
        this.refresh(cx);
      } finally {
        this.connecting = false;
      }
    });
  }

  disconnect(cx) {
    this.task(cx, async () => {
      await signOut();
      this.model.signedOut = true;
      this.say("Signed out of Linear.");
    });
  }

  // ── what a row looks like ──────────────────────────────────────────────

  // What herdr and GitHub know that an issue can be matched against (flight.js).
  world() {
    return { panes: panes(), spaces: spaces(), agents: agents(), pullRequests: this.model.openPullRequests(), runs: this.model.runs };
  }

  marksOf(row, world) {
    return row.issue ? flightMarks(row.issue, world) : [];
  }

  documentFor(row, world) {
    return documentOf(row, this.model.readOf(row), this.marksOf(row, world));
  }

  // The chosen row's document; null when no row is chosen.
  document() {
    const row = this.model.chosen();
    return row ? this.documentFor(row, this.world()) : null;
  }

  // ── drawing ────────────────────────────────────────────────────────────

  render() {
    const t = theme();
    const hub = v_flex()
      .id("linear-hub")
      .track_focus(this.keys)
      .on_key_down((event, cx) => this.keyDown(event, cx))
      .on_mouse_down_out(() => this.close())
      .child(draw.tabBar(t, TABS, this.model.tab, this.model.tabCounts(), this.model.isLoading(), (i, cx) => this.clicked(cx, () => this.model.selectTab(i))))
      .child(this.body(t))
      .child(draw.statusLine(t, this.modeLabel(), this.sign(), this.prompt.input, Boolean(this.prompt.name), this.hints(), this.statusNote(), this.pending()));
    return draw.frame(t, hub);
  }

  // Over the list: where you are inside a tab, else its saved views, else the list's name.
  listTitle(t) {
    const tab = TABS[this.model.tab];
    if (this.model.drilled.length) return draw.breadcrumb(t, [tab.label, ...this.model.drilled.map((source) => source.title)]);
    const chips = this.model.chips(tab);
    if (chips.length) return draw.viewChips(t, chips, this.model.view(tab).id, (i, cx) => this.clicked(cx, () => this.model.selectView(i)));
    return draw.listName(t, this.model.source().title);
  }


  body(t) {
    if (this.work) return draw.workView(t, this.work);
    if (this.help) return draw.helpScreen(t, filterHelp(HELP, this.helpFilter));
    if (this.menu) return draw.menuBox(t, this.menu);
    if (this.model.needsSignIn()) return draw.connectScreen(t, this.connecting);
    const world = this.world();
    const row = this.model.chosen();
    const list = draw.listColumn(draw.listHeader(this.listTitle(t)), this.listBody(t, world));
    if (!this.model.preview && !(this.reading && row)) return list;
    const document = row ? draw.documentView(t, this.documentFor(row, world), this.documentScroll(), (url, cx) => this.openUrl(url, cx)) : draw.emptyPreview();
    // Read with the preview hidden, an issue has the whole width.
    if (!this.model.preview) return document;
    return draw.split(t, list, document, this.reading);
  }

  // The document's scroll, as drawing needs it.
  documentScroll() {
    return this.scroller.view(this.blockCount());
  }

  listBody(t, world) {
    const list = this.model.list();
    const rows = this.model.shown();
    if (rows.length > 0) return this.rowList(t, rows, world);
    if (list.error) return draw.message(t, list.error).text_color(t.blocked);
    if (list.loading) return draw.message(t, "Loading…");
    return draw.message(t, this.model.filter ? `Nothing here matches "${this.model.filter}". Enter looks in all of Linear.` : this.model.source().empty);
  }

  rowList(t, rows, world) {
    const chosen = this.model.cursor();
    const selected = this.model.selection();
    const { entries } = listEntries(rows);
    const keyOf = (i) => (entries[i].row ? `row-${entries[i].row.id}` : `heading-${entries[i + 1].row.id}`);
    const look = (entry) => ({ chosen: entry.index === chosen, selected: selected.includes(entry.row), marks: this.marksOf(entry.row, world) });
    const drawEntry = (entry) => (entry.row ? draw.rowLine(t, entry.row, look(entry)) : draw.heading(t, entry));
    return div().relative().flex_1().min_h(0)
      .child(v_virtual_list("hub-rows", entries.length, entries.map((e) => (e.row ? draw.ROW_H : draw.HEADING_H)), keyOf,
        (range) => entries.slice(range.start, range.end).map(drawEntry)).track_scroll(this.listScroll).size_full()
        .on_item_click((key, cx) => this.clickedRow(entries.find((e, i) => keyOf(i) === key), cx)))
      .child(Scrollbar.vertical("hub-rows").absolute().inset_0());
  }

  // A click chooses a row; on the chosen one, it does what Enter does.
  clickedRow(entry, cx) {
    if (entry?.row == null) return;
    const again = entry.index === this.model.cursor();
    this.clicked(cx, () => (again ? ACTIONS.enter(this, cx) : this.model.setCursor(entry.index)));
  }

  // A click leaves whatever was being read, and the keyboard stays with the list.
  clicked(cx, change) {
    this.reading = false;
    change();
    this.keys.focus();
    this.changed(cx);
  }

  modeLabel() {
    return this.prompt.kind()?.label ?? MODE_LABEL[this.mode()];
  }

  // What the bottom line is asking for; a kept filter shows as the search it was.
  sign() {
    if (this.prompt.name) return this.prompt.kind().sign;
    return this.searchText() ? "/" : "";
  }

  // What just happened, else what is wrong with the list on screen.
  statusNote() {
    if (this.note.text) return this.note;
    const error = this.model.list().error;
    if (error && this.mode() === "list") return { text: error, failed: true };
    return NO_NOTE;
  }

  // A command still being typed, as vim shows it; else how many rows are selected.
  pending() {
    if (this.waiting !== NO_KEYS) return this.waiting.prefix;
    if (this.model.anchor !== null) return `${this.model.selection().length} selected`;
    return "";
  }
}

// The branch of the terminal the hub was opened over; the shown space's when the app reports
// no terminal under an overlay.
function branchYouAreOn() {
  const pane = panes().find((p) => p.pane === focused()?.pane);
  return pane?.branch ?? spaces().find((s) => s.active)?.branch ?? null;
}

function clamp(index, count) {
  return Math.max(0, Math.min(index, count - 1));
}

// Timers keep running while the window is hidden (herdr 0.1.18); polling then only costs CPU.
function windowShown() {
  return window()?.visible !== false;
}
