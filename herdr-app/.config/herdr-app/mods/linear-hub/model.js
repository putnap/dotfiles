// What the hub is showing: the tab, its saved view, what was drilled into, each list's rows,
// and which row is chosen. It knows nothing of keys or drawing: main.js asks it and tells it.

import { SignedOut } from "./auth.js";
import { PAGE_LIMIT, project as readProject, savedViews, agentRuns } from "./linear.js";
import { readWholeIssue } from "./context.js";
import { isIssueBranch } from "./flight.js";
import { TABS } from "./sources.js";
import { filterRows, foldRows, foldId, keepCursor, rowsWithState } from "./rows.js";

// The rows kept between openings; renamed when a row's shape changes.
const CACHE = "lists:5";
const NOT_READ = { rows: [], error: null, loading: true };
// The rows there is more to read about, for the preview: how, and under which id it is kept.
const READERS = {
  issue: { id: (row) => row.issue.id, read: readWholeIssue },
  project: { id: (row) => row.project.id, read: readProject },
};

export class Model {
  constructor() {
    this.tab = savedTab();
    this.views = readJson("views") ?? []; // Linear's saved views, as chips: { id, name, page }
    this.viewIds = readJson("chosenChips") ?? {}; // tab id -> its chosen chip's id
    this.folds = readJson("folds") ?? {}; // source key -> its folded groups
    this.preview = localStorage.getItem("preview") !== "off";
    this.drilled = []; // the sources opened from the tab, innermost last
    this.lists = cachedLists(); // source key -> { rows, error, loading }
    this.cursors = {}; // source key -> { index, id } of its chosen row
    this.read = {}; // issue or project id -> what reading it added
    this.askedFor = new Set(); // the ids a read was started for, so none is started twice unasked
    this.runs = {}; // issue id -> the Hub agent's latest run on it: { status, by }
    this.filter = "";
    this.anchor = null; // where a visual selection started
    this.signedOut = false;
  }

  // ── tabs and saved views ───────────────────────────────────────────────

  // A tab's chips: its own; or its home, then the saved views Linear pins on its page that
  // have no tab to themselves. None for a tab with neither.
  chips(tab) {
    if (tab.chips) return tab.chips;
    if (!tab.page) return [];
    const ownTab = new Set(TABS.map((other) => other.viewName));
    return [tab.home, ...this.views.filter((v) => v.page === tab.page && !ownTab.has(v.name))];
  }

  // The view a tab is on: the saved view it is named for, else its chosen chip while it still
  // has it, else its first. Null for a tab without views.
  view(tab) {
    if (tab.viewName) return this.views.find((v) => v.name === tab.viewName) ?? { id: null, name: tab.viewName };
    const chips = this.chips(tab);
    return chips.find((v) => v.id === this.viewIds[tab.id]) ?? chips[0] ?? null;
  }

  tabSource(tab) {
    return tab.source(this.view(tab));
  }

  selectTab(index) {
    if (index >= TABS.length) return;
    this.tab = index;
    this.drilled = [];
    this.anchor = null;
    this.filter = "";
    localStorage.setItem("tab", TABS[index].id);
  }

  selectTabNamed(id) {
    const index = TABS.findIndex((tab) => tab.id === id);
    if (index >= 0) this.selectTab(index);
  }

  // Goes to the issue whose branch you are on, in the first tab whose list has it.
  openOn(branch) {
    if (!branch) return;
    for (const [index, tab] of TABS.entries()) {
      const rows = this.lists[this.tabSource(tab).key]?.rows ?? [];
      const row = rows.find((r) => r.issue && isIssueBranch(branch, r.issue));
      if (!row) continue;
      this.selectTab(index);
      this.setFolds(this.foldsOf().filter((group) => group !== row.group));
      return this.pointAt(row.id);
    }
  }

  stepTab(delta) {
    this.selectTab((this.tab + delta + TABS.length) % TABS.length);
  }

  selectView(index) {
    const tab = TABS[this.tab];
    this.viewIds[tab.id] = this.chips(tab)[index].id;
    this.filter = "";
    localStorage.setItem("chosenChips", JSON.stringify(this.viewIds));
  }

  stepView(delta) {
    const tab = TABS[this.tab];
    const chips = this.chips(tab);
    if (chips.length === 0 || this.drilled.length) return;
    this.selectView((chips.indexOf(this.view(tab)) + delta + chips.length) % chips.length);
  }

  async loadRuns() {
    this.runs = await agentRuns();
  }

  async loadViews() {
    this.views = await savedViews();
    localStorage.setItem("views", JSON.stringify(this.views));
  }

  // ── lists ──────────────────────────────────────────────────────────────

  // The list on screen: the innermost opened, else the tab's.
  source() {
    return this.drilled[this.drilled.length - 1] ?? this.tabSource(TABS[this.tab]);
  }

  // Every list worth reading again: each tab's (every view of a tab with chips of its own,
  // which are few and are read from elsewhere too), and what was drilled into.
  sources() {
    const ofTabs = TABS.flatMap((tab) => (tab.chips ? tab.chips.map(tab.source) : [this.tabSource(tab)]));
    return [...ofTabs, ...this.drilled];
  }

  list() {
    return this.lists[this.source().key] ?? NOT_READ;
  }

  isUnread(source) {
    return !(source.key in this.lists);
  }

  isLoading() {
    return Object.values(this.lists).some((list) => list.loading);
  }

  needsSignIn() {
    return this.signedOut && this.source().linear;
  }

  // What each tab counts: its rows (those its source says to count), with a + when Linear
  // has more than it handed over. Nothing for a tab with none, or not read yet.
  tabCounts() {
    return TABS.map((tab) => {
      const source = this.tabSource(tab);
      const rows = this.lists[source.key]?.rows ?? [];
      const count = source.count ? source.count(rows) : rows.length;
      return count ? `${count}${rows.length >= PAGE_LIMIT ? "+" : ""}` : null;
    });
  }

  // The open pull requests any list holds, for marking the issues they belong to.
  openPullRequests() {
    const rows = Object.values(this.lists).flatMap((list) => list.rows);
    return rows.filter((row) => row.pullRequest?.state === "open").map((row) => row.pullRequest);
  }

  // Reads a list. It never throws: what went wrong is kept on the list. Only a Linear list can
  // say you're signed out, and only a Linear answer that you're not. Asked again while it is
  // being read, it is read once more after: the first answer may predate what changed.
  async load(source) {
    const list = this.lists[source.key] ?? { rows: [], error: null, loading: false, again: false };
    if (list.loading) {
      list.again = true;
      return;
    }
    list.loading = true;
    this.lists[source.key] = list;
    try {
      list.rows = await source.load();
      list.error = null;
      if (source.linear) this.signedOut = false;
      this.cacheTabLists();
    } catch (e) {
      if (e instanceof SignedOut) this.signedOut = true;
      else list.error = String(e.message ?? e);
    }
    list.loading = false;
    if (list.again) {
      list.again = false;
      await this.load(source);
    }
  }

  drill(source) {
    this.drilled.push(source);
    this.filter = "";
  }

  // A list that was read on the way here (what a lookup found) is shown as it is.
  drillInto(source, rows) {
    this.lists[source.key] = { rows, error: null, loading: false, again: false };
    this.drill(source);
  }

  // Out of what was drilled into; false when already on the tab's own list.
  back() {
    if (this.drilled.length === 0) return false;
    this.drilled.pop();
    this.filter = "";
    return true;
  }

  // What the tabs show is kept between openings, so the hub opens with its lists in place.
  cacheTabLists() {
    const keys = TABS.map((tab) => this.tabSource(tab).key).filter((key) => this.lists[key]);
    localStorage.setItem(CACHE, JSON.stringify(Object.fromEntries(keys.map((key) => [key, this.lists[key].rows]))));
  }

  // ── rows and the cursor ────────────────────────────────────────────────

  // A filter shows every match, folded or not, as vim's search opens folds.
  shown() {
    const rows = this.list().rows;
    return this.filter ? filterRows(rows, this.filter) : foldRows(rows, this.foldsOf());
  }

  cursor() {
    const saved = this.cursors[this.source().key] ?? { index: 0, id: null };
    return keepCursor(this.shown(), saved.id, saved.index);
  }

  chosen() {
    return this.shown()[this.cursor()] ?? null;
  }

  setCursor(index) {
    const rows = this.shown();
    const at = Math.max(0, Math.min(index, rows.length - 1));
    this.cursors[this.source().key] = { index: at, id: rows[at]?.id ?? null };
  }

  // Past either end comes round to the other, as n does in vim.
  moveWrapped(delta) {
    const count = this.shown().length;
    if (count) this.setCursor((((this.cursor() + delta) % count) + count) % count);
  }

  pointAt(rowId) {
    this.setCursor(Math.max(0, this.shown().findIndex((row) => row.id === rowId)));
  }

  setFilter(text) {
    if (text === this.filter) return;
    this.filter = text;
    this.setCursor(0);
  }

  togglePreview() {
    this.preview = !this.preview;
    localStorage.setItem("preview", this.preview ? "on" : "off");
  }

  // Shows issues in their new state at once, in every list. The cursor stays where the first
  // of them was, so the next row comes under it, as after vim's dd.
  showInState(issueIds, state) {
    const at = Math.min(this.cursor(), this.anchor ?? Infinity);
    for (const list of Object.values(this.lists)) list.rows = rowsWithState(list.rows, issueIds, state);
    this.endSelection();
    this.setCursor(at);
  }

  // ── folds ──────────────────────────────────────────────────────────────

  // The folded groups of the list on screen: as you left them, else as its source starts.
  foldsOf() {
    const source = this.source();
    return this.folds[source.key] ?? source.folded ?? [];
  }

  setFolds(groups) {
    this.folds[this.source().key] = groups;
    localStorage.setItem("folds", JSON.stringify(this.folds));
  }

  // Folds the chosen row's group; the cursor lands on the row that stands for it.
  fold() {
    const row = this.chosen();
    if (!row || row.kind === "fold" || this.filter) return;
    this.setFolds([...this.foldsOf(), row.group]);
    this.pointAt(foldId(row.group));
  }

  unfold() {
    const row = this.chosen();
    if (row?.kind !== "fold") return;
    this.setFolds(this.foldsOf().filter((group) => group !== row.group));
    this.pointAt(this.firstOf(row.group).id);
  }

  toggleFold() {
    if (this.chosen()?.kind === "fold") this.unfold();
    else this.fold();
  }

  foldAll() {
    const row = this.chosen();
    if (!row || this.filter) return;
    this.setFolds([...new Set(this.list().rows.map((r) => r.group))]);
    this.pointAt(foldId(row.group));
  }

  unfoldAll() {
    const row = this.chosen();
    this.setFolds([]);
    if (row?.kind === "fold") this.pointAt(this.firstOf(row.group).id);
  }

  firstOf(group) {
    return this.list().rows.find((row) => row.group === group);
  }

  // ── what a key acts on ─────────────────────────────────────────────────

  select() {
    this.anchor = this.cursor();
  }

  endSelection() {
    this.anchor = null;
  }

  // The rows from where V was pressed to the cursor.
  selection() {
    if (this.anchor === null) return [];
    const [from, to] = [this.anchor, this.cursor()].sort((a, b) => a - b);
    return this.shown().slice(from, to + 1);
  }

  // The rows a key acts on: a visual selection's, else the chosen one.
  chosenRows() {
    return this.anchor === null ? [this.chosen()].filter(Boolean) : this.selection();
  }

  // The issues a key acts on.
  subjects() {
    return this.chosenRows().map((row) => row.issue).filter(Boolean);
  }

  // ── reading a row ──────────────────────────────────────────────────────

  canRead(row) {
    return row.kind in READERS;
  }

  // What reading the row added to it; an empty object until it was read.
  readOf(row) {
    return (this.canRead(row) && this.read[READERS[row.kind].id(row)]) || {};
  }

  // The chosen row, the one before it and the few after: those there is more to read about
  // that wasn't read yet, so the preview is there before the cursor is.
  unreadNear(ahead) {
    const at = this.cursor();
    return this.shown().slice(Math.max(0, at - 1), at + 1 + ahead).filter((row) => this.canRead(row) && !this.askedFor.has(READERS[row.kind].id(row)));
  }

  async readRow(row) {
    const reader = READERS[row.kind];
    const id = reader.id(row);
    this.askedFor.add(id);
    this.read[id] = await reader.read(id);
  }
}

function savedTab() {
  const index = TABS.findIndex((tab) => tab.id === localStorage.getItem("tab"));
  return index < 0 ? 0 : index;
}

function cachedLists() {
  const rowsByKey = readJson(CACHE) ?? {};
  return Object.fromEntries(Object.entries(rowsByKey).map(([key, rows]) => [key, { rows, error: null, loading: false, again: false }]));
}

function readJson(name) {
  try {
    return JSON.parse(localStorage.getItem(name));
  } catch {
    return null;
  }
}
