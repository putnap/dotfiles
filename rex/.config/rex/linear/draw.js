// What herdr's hub draws (mods/linear-hub/draw.js and the drawing in hub.js and pane.js), in a terminal's cells: the same
// parts under the same names. Measures its names leave out are herdr's in points, one column being 8 and one line 20.
import { MODS } from "./modules.js";
import { cut, widthOf } from "./screen.js";
import { markdownLines } from "./markdown.js";
import { imagePicture, imageSize } from "./images.js";

const { TABS } = await import("mods/linear-hub/sources.js");
const { HELP, filterHelp } = await import("mods/linear-hub/keys.js");
const { listEntries } = await import("mods/linear-hub/rows.js");
const { BLOCK_GAP } = await import("mods/linear-hub/scroller.js");

const PRIORITY_ICONS = { 1: "linear-hub/icons/priority-urgent", 2: "linear-hub/icons/priority-high", 3: "linear-hub/icons/priority-medium", 4: "linear-hub/icons/priority-low" };
const STATUS_ICONS = { triage: "lin-triage", backlog: "lin-backlog", unstarted: "lin-todo", planned: "lin-todo", started: "lin-prog", paused: "lin-backlog", completed: "lin-done", canceled: "lin-canceled", duplicate: "lin-canceled" };
const SPINNER_FRAMES = ["⣤⣀⣀", "⣀⣤⣀", "⣀⣀⣤", "⣀⣤⣀"];
export const SPINNER_MS = 220;
const ICON = 14;
const LIST_SHARE = 0.55;

// Where things stand, in columns and lines. A row takes two lines, so that its card is as high as herdr's (30).
const EDGE = 2;
const TABS_AT = 1, HEADER_AT = 3, BODY_AT = 5;
const ROW_LINES = 2;
const ROW_HEIGHT = 30, PILL_HEIGHT = 26, CHIP_HEIGHT = 20;
const KEY_AT = 3, KEY_WIDTH = 10, TITLE_AT = 14;
const DETAIL_WIDTH = 32, TAG_WIDTH = 43, KEPT_FILTER_WIDTH = 22;
const HELP_KEY_WIDTH = 17, HELP_WIDTH = 55, HELP_MAX_WIDTH = 77, HELP_GAP = 4;
const PROPERTY_LABEL_WIDTH = 9;
const WHEEL_LINES = 3;

export function drawHub(s, t, hub, cx) {
  tabBar(s, t, hub, cx);
  body(s, t, hub, cx);
  statusLine(s, t, hub, cx);
}

export function drawContext(s, t, pane, cx) {
  const branch = pane.branchNow();
  if (branch !== pane.branch) pane.follow(branch, cx);
  const place = { x: EDGE, y: 1, width: s.columns - 2 * EDGE, height: s.rows - 1 };
  const document = pane.document();
  if (document) documentView(s, t, place, document, pane.scroller, (url) => pane.open(url, cx), cx);
  else message(s, t, place, pane.reason());
}

// ── the frame ────────────────────────────────────────────────────────────────

function tabBar(s, t, hub, cx) {
  const counts = hub.model.tabCounts();
  let x = EDGE;
  TABS.forEach((tab, i) => {
    const count = counts[i] === null ? [] : [["  "], [String(counts[i])]];
    x = pill(s, t, x, TABS_AT, [[String(i + 1), t.accent], [" "], [tab.label], ...count], i === hub.model.tab, () => hub.clicked(cx, () => hub.model.selectTab(i)));
  });
  if (hub.model.isLoading()) s.text(s.columns - EDGE - 3, TABS_AT, spinner(), { color: t.working });
}

// parts: [text, color], no color being the pill's own. Answers where the next one starts.
function pill(s, t, x, y, parts, isActive, does) {
  const width = parts.reduce((sum, [text]) => sum + widthOf(text), 0);
  if (isActive || s.points(x - 1, y, width + 2)) behind(s, x, y, width, 10, PILL_HEIGHT, isActive ? t.raised : t.hover, 7);
  s.onClick(x - 1, y, width + 2, does);
  for (const [text, color] of parts) x = s.text(x, y, text, { color: color ?? (isActive ? t.foreground : t.muted) });
  return x + 3;
}

// What lies over what: a row's card, then what stands on it.
const ROW = 1, ON_ROW = 2;

// A card behind text, reaching so many points past its ends, in the middle of its line.
function behind(s, x, y, width, reach, height, color, radius, layer = ON_ROW) {
  const { cell } = s;
  const middle = (y + 0.5) * cell.height;
  s.card(x * cell.width - reach, middle - height / 2, (x + width) * cell.width + reach, middle + height / 2, color, radius, layer);
}

const spinner = () => SPINNER_FRAMES[Math.floor(Date.now() / SPINNER_MS) % SPINNER_FRAMES.length];

function body(s, t, hub, cx) {
  const whole = { x: EDGE, y: HEADER_AT, width: s.columns - 2 * EDGE, height: s.rows - HEADER_AT - 2 };
  if (hub.work) return workView(s, t, whole, hub.work);
  if (hub.help) return helpScreen(s, t, whole, hub, cx);
  if (hub.menu) return menuBox(s, t, whole, hub.menu);
  if (hub.model.needsSignIn()) return connectScreen(s, t, whole, hub.connecting);
  const { model, reading } = hub;
  const world = hub.world();
  const row = model.chosen();
  if (!model.preview && !(reading && row)) return listColumn(s, t, whole, hub, world, cx);
  const openUrl = (url) => hub.openUrl(url, cx);
  const read = (place) => row && documentView(s, t, place, hub.documentFor(row, world), hub.scroller, openUrl, cx);
  if (!model.preview) return read(whole);
  const list = { ...whole, width: Math.floor(whole.width * LIST_SHARE) };
  const line = list.x + list.width + 1;
  listColumn(s, t, list, hub, world, cx);
  // Lit while the document is the one being read.
  for (let y = whole.y; y < whole.y + whole.height; y++) s.text(line, y, reading ? "┃" : "│", { color: reading ? t.accent : t.border });
  read({ ...whole, x: line + 2, width: whole.x + whole.width - line - 2 });
}

// ── the list ─────────────────────────────────────────────────────────────────

function listColumn(s, t, place, hub, world, cx) {
  s.within(place.x - 1, place.y, place.width + 1, 1, () => listTitle(s, t, place, hub, cx));
  const below = { ...place, y: BODY_AT, height: place.height - (BODY_AT - HEADER_AT) };
  const { model } = hub;
  const { error, loading } = model.list();
  if (model.shown().length > 0) return rowList(s, t, below, hub, world, cx);
  if (error) return message(s, t, below, error, t.blocked);
  if (loading) return message(s, t, below, "Loading…");
  message(s, t, below, model.filter ? `Nothing here matches "${model.filter}". Enter looks in all of Linear.` : model.source().empty);
}

// Where you are inside a tab, else its saved views, else the list's name.
function listTitle(s, t, { x, y }, hub, cx) {
  const { model } = hub;
  const tab = TABS[model.tab];
  const chips = model.chips(tab);
  if (model.drilled.length) return breadcrumb(s, t, x, y, [tab.label, ...model.drilled.map((source) => source.title)]);
  if (chips.length === 0) return s.text(x, y, model.source().title, { color: t.muted });
  const active = model.view(tab).id;
  chips.forEach((view, i) => { x = pill(s, t, x, y, [[view.name]], view.id === active, () => hub.clicked(cx, () => model.selectView(i))); });
}

function breadcrumb(s, t, x, y, titles) {
  titles.forEach((title, i) => {
    x = s.text(x, y, i === 0 ? "‹ " : " / ", { color: t.dim });
    x = s.text(x, y, title, { color: i === titles.length - 1 ? t.foreground : t.muted });
  });
}

function rowList(s, t, place, hub, world, cx) {
  const { model, listScroll } = hub;
  const { entries } = listEntries(model.shown());
  const chosen = model.cursor();
  const selected = new Set(model.selection());
  const lines = entries.length * ROW_LINES;
  followWanted(listScroll, place.height, lines);
  s.onWheel(place.x, place.y, place.width, place.height, (by) => { listScroll.top = within(listScroll.top + by * WHEEL_LINES, lines - place.height); });
  s.within(place.x - 2, place.y, place.width + 2, place.height, () => {
    entries.forEach((entry, i) => {
      const at = { ...place, y: place.y + i * ROW_LINES - listScroll.top };
      if (!s.shows(at.y)) return;
      if (!entry.row) return heading(s, t, at, entry);
      s.onClick(at.x - 1, at.y, at.width + 1, () => hub.clickedRow(entry, cx));
      rowLine(s, t, at, entry.row, { chosen: entry.index === chosen, selected: selected.has(entry.row), marks: hub.marksOf(entry.row, world) });
    });
  });
}

const within = (top, last) => Math.max(0, Math.min(top, last));

// Brings the entry that was asked for in sight, and no more than that.
function followWanted(scroll, height, lines) {
  if (scroll.wanted !== null) {
    const first = scroll.wanted * ROW_LINES;
    if (first < scroll.top) scroll.top = first;
    if (first + ROW_LINES > scroll.top + height) scroll.top = first + ROW_LINES - height;
    scroll.wanted = null;
  }
  scroll.top = within(scroll.top, lines - height);
}

function heading(s, t, { x, y }, entry) {
  const after = s.text(x, y, entry.heading, { color: t.muted });
  s.text(after + 1, y, String(entry.count), { color: t.dim });
}

function rowLine(s, t, { x, y, width }, row, look) {
  const isFold = row.kind === "fold";
  const subject = row.issue ?? row.project;
  if (look.chosen || look.selected) behind(s, x, y, width - 1, 10, ROW_HEIGHT, look.chosen ? t.selected : t.raised, 6, ROW);
  rowMark(s, t, x, y, row);
  if (!isFold) s.text(x + KEY_AT, y, cut(row.key, KEY_WIDTH), { color: t.muted });
  let right = x + width - 1;
  if (row.kind === "issue" || row.kind === "project") {
    right -= 2;
    priorityIcon(s, t, right, y, subject.priority);
    right -= 1;
  }
  const detail = cut(row.detail ?? "", DETAIL_WIDTH);
  right -= widthOf(detail);
  s.text(right, y, detail, { color: t.dim });
  for (const mark of look.marks.toReversed()) {
    right -= widthOf(mark.text) + 2;
    chip(s, t, right, y, mark.text, toneOf(t, mark.tone));
  }
  const from = x + (isFold ? KEY_AT : TITLE_AT);
  s.text(from, y, cut(row.title.replace(/\s/g, " "), right - 2 - from), { color: isFold ? t.muted : t.foreground });
}

function chip(s, t, x, y, text, color) {
  behind(s, x, y, widthOf(text), 6, CHIP_HEIGHT, t.raised, 5);
  return s.text(x, y, text, { color });
}

// A fold's arrow, an issue's or a project's status, a pull request's state, else its color's dot.
function rowMark(s, t, x, y, row) {
  const status = row.issue?.state ?? row.project?.status;
  if (row.kind === "fold") s.text(x, y, "▸", { color: t.muted });
  else if (status) statusIcon(s, t, x, y, status);
  else if (row.icon) modIcon(s, x, y, row.icon, colorOf(t, row));
  else s.text(x, y, "●", { color: colorOf(t, row) });
}

function statusIcon(s, t, x, y, status) {
  const name = status.type === "started" && /review/i.test(status.name) ? "lin-review" : STATUS_ICONS[status.type] ?? "lin-todo";
  modIcon(s, x, y, `linear/icons/${name}`, status.color ?? t.dim);
}

function priorityIcon(s, t, x, y, priority) {
  if (PRIORITY_ICONS[priority]) modIcon(s, x, y, PRIORITY_ICONS[priority], priority === 1 ? t.blocked : t.muted);
}

function modIcon(s, x, y, icon, color) {
  s.icon(x, y, `${MODS}/${icon}.svg`, color, ICON);
}

const colorOf = (t, row) => row.color ?? (row.tone ? toneOf(t, row.tone) : t.dim);
const toneOf = (t, tone) => (tone ? t[tone] : t.muted);

// ── a document ───────────────────────────────────────────────────────────────

function documentView(s, t, place, doc, scroller, openUrl, cx) {
  s.within(place.x - 1, place.y, place.width + 1, place.height, () => {
    facts(s, t, place, doc.facts);
    let y = place.y + 2;
    for (const line of wrapped(doc.title, place.width)) s.text(place.x, y++, line, { color: t.foreground, bold: true });
    if (doc.tags.length) y = tags(s, t, place, y + 1, doc.tags);
    if (doc.properties.length) y = properties(s, t, place, y + 1, doc.properties);
    s.text(place.x, y, "─".repeat(place.width), { color: t.border });
    documentText(s, t, { ...place, y: y + 1, height: place.y + place.height - y - 1 }, doc, scroller, openUrl, cx);
  });
}

function wrapped(text, width) {
  const lines = [""];
  for (const word of text.split(/\s+/)) {
    const longer = lines.at(-1) ? `${lines.at(-1)} ${word}` : word;
    if (widthOf(longer) > width && lines.at(-1)) lines.push(word);
    else lines[lines.length - 1] = longer;
  }
  return lines;
}

function facts(s, t, { x, y }, all) {
  for (const fact of all) {
    const isIcon = fact.status || PRIORITY_ICONS[fact.priority] || fact.icon;
    if (fact.status) statusIcon(s, t, x, y, fact.status);
    if (fact.priority) priorityIcon(s, t, x, y, fact.priority);
    if (fact.icon) modIcon(s, x, y, fact.icon, toneOf(t, fact.tone));
    x = s.text(x + (isIcon ? 3 : 0), y, fact.text, { color: fact.status ? t.foreground : toneOf(t, fact.tone) }) + 2;
  }
}

// Answers the line under them.
function tags(s, t, place, y, all) {
  let x = place.x + 1;
  for (const tag of all) {
    const dot = tag.color ? 2 : 0;
    const text = cut(tag.text, Math.min(TAG_WIDTH, place.width - 2) - dot);
    const width = widthOf(text) + dot;
    if (x > place.x + 1 && x + width + 1 > place.x + place.width) { x = place.x + 1; y += 2; }
    behind(s, x, y, width, 8, 22, t.raised, 6);
    if (tag.color) s.text(x, y, "●", { color: tag.color });
    s.text(x + dot, y, text, { color: toneOf(t, tag.tone) });
    x += width + 3;
  }
  return y + 2;
}

function properties(s, t, place, y, all) {
  for (const { label, values } of all) {
    s.text(place.x, y, label, { color: t.dim });
    let x = place.x + PROPERTY_LABEL_WIDTH;
    for (const { text, tone, icon } of values) {
      const width = widthOf(text) + (icon ? 3 : 0);
      if (x > place.x + PROPERTY_LABEL_WIDTH && x + width > place.x + place.width) { x = place.x + PROPERTY_LABEL_WIDTH; y++; }
      if (icon) modIcon(s, x, y, icon, t[tone]);
      x = s.text(x + (icon ? 3 : 0), y, cut(text, place.x + place.width - x - 3), { color: t[tone] }) + 2;
    }
    y++;
  }
  return y;
}

// It scrolls by blocks. The scroller counts the gap between two as BLOCK_GAP; here that is a line, so a line is as much.
function documentText(s, t, place, doc, scroller, openUrl, cx) {
  if (doc.loading) return message(s, t, place, "Loading…");
  if (doc.blocks.length === 0) return message(s, t, place, doc.empty);
  const drawn = doc.blocks.map((block) => blockOf(block, place.width, t, s.cell));
  const { from, measurePane, measureBlock } = scroller.view(drawn.length);
  measurePane(place.height * BLOCK_GAP, cx);
  drawn.forEach((block, i) => measureBlock(i, block.height * BLOCK_GAP, cx));
  s.onWheel(place.x, place.y, place.width, place.height, (by) => scroller.to(scroller.view(drawn.length).from + by, drawn.length));
  s.within(place.x - 1, place.y, place.width + 1, place.height, () => {
    let y = place.y;
    for (const block of drawn.slice(from)) {
      if (y >= place.y + place.height) break;
      block.draw(s, place.x, y, place.y + place.height, openUrl);
      y += block.height + 1;
    }
  });
}

const known = new Map(); // a block's markdown at a width -> its lines, as every key draws all of it again

// { height, draw(s, x, y, bottom, openUrl) }
function blockOf(block, width, t, cell) {
  if (block.image) return imageBlock(block.image, width, cell);
  const name = `${width} ${block.markdown}`;
  if (!known.has(name)) known.set(name, markdownLines(block.markdown, width, t));
  const lines = known.get(name);
  return { height: lines.length, draw: (s, x, y, _bottom, openUrl) => lines.forEach((line, i) => textLine(s, t, x, y + i, width, line, openUrl)) };
}

function textLine(s, t, x, y, width, line, openUrl) {
  if (line.fill) s.text(x, y, " ".repeat(width), { back: line.fill });
  if (line.head) tableHead(s, x, y, line.head);
  for (const { x: at, text, look, href, isCode } of line.pieces) {
    if (isCode) behind(s, x + at, y, widthOf(text), 3, 17, t.raised, 4);
    if (href) s.onClick(x + at, y, widthOf(text), () => openUrl(href));
    s.text(x + at, y, text, line.fill ? { ...look, back: line.fill } : look);
  }
}

// Between the middles of the lines around it, where their strokes are.
function tableHead(s, x, y, { columns, lines, color }) {
  const { width, height } = s.cell;
  const bottom = Math.min((y + lines + 0.5) * height, s.view.bottom * height);
  s.card((x + 0.5) * width, (y + 0.5) * height, (x + columns + 0.5) * width, bottom, color, 0, ROW);
}

// At its own size, smaller when the pane is.
function imageBlock(path, width, cell) {
  const size = imageSize(path);
  if (!size) return { height: 1, draw: (s, x, y) => s.text(x, y, "(this image can't be shown)", { color: "#6c7086" }) };
  const columns = Math.min(width, Math.ceil(size.width / cell.width));
  const height = Math.max(1, Math.round((columns * cell.width * size.height) / size.width / cell.height));
  return { height, draw: (s, x, y, bottom) => s.image(imagePicture(path, size, { column: x, row: y, columns, rows: height, shown: Math.min(height, bottom - y) })) };
}

// ── the other screens ────────────────────────────────────────────────────────

// Its title, then its steps, ticked when done and the one under way spinning.
function workView(s, t, place, work) {
  const current = work.steps.findIndex((step) => !step.done);
  const title = cut(work.title, Math.min(70, place.width));
  const width = Math.max(widthOf(title), ...work.steps.map((step) => widthOf(step.text) + 4));
  const x = place.x + Math.max(0, Math.floor((place.width - width) / 2));
  let y = place.y + Math.max(0, Math.floor((place.height - 2 - 2 * work.steps.length) / 2));
  s.text(x, y, title, { color: t.foreground, bold: true });
  work.steps.forEach((step, i) => {
    y += 2;
    if (step.done) modIcon(s, x, y, "linear/icons/check", t.done);
    else if (i === current) s.text(x, y, spinner(), { color: t.working });
    else modIcon(s, x, y, "linear/icons/idle", t.dim);
    s.text(x + 4, y, step.text, { color: step.done || i === current ? t.foreground : t.dim });
  });
}

function menuBox(s, t, place, menu) {
  s.text(place.x, place.y, menu.title, { color: t.muted });
  const height = place.height - 2;
  const top = Math.max(0, menu.at * ROW_LINES + ROW_LINES - height);
  s.within(place.x - 2, place.y + 2, place.width + 2, height, () => menu.items.forEach((item, i) => {
    const [x, y] = [place.x, place.y + 2 + i * ROW_LINES - top];
    if (i === menu.at) behind(s, x, y, place.width - 1, 10, ROW_HEIGHT, t.selected, 6, ROW);
    if (i < 9) s.text(x, y, String(i + 1), { color: t.dim });
    if (item.status) statusIcon(s, t, x + 3, y, item.status);
    else s.text(x + 3, y, "●", { color: t.dim });
    s.text(x + 6, y, cut(item.label, place.width - 16), { color: t.foreground });
    if (item.current) s.text(x + place.width - 8, y, "current", { color: t.dim });
  }));
}

// A card per section, as many side by side as the pane is wide.
function helpScreen(s, t, place, hub, cx) {
  const sections = filterHelp(HELP, hub.helpFilter);
  if (sections.length === 0) return message(s, t, place, "No key matches.");
  const beside = Math.max(1, Math.floor((place.width + HELP_GAP) / (HELP_WIDTH + HELP_GAP)));
  const width = Math.min(HELP_MAX_WIDTH, Math.floor((place.width - (beside - 1) * HELP_GAP) / beside));
  const lines = sections.map(([title, keys]) => helpLines(t, title, keys, width));
  hub.helpTop = within(hub.helpTop ?? 0, helpHeight(lines, beside) - place.height);
  s.onWheel(place.x, place.y, place.width, place.height, (by) => { hub.helpTop += by * WHEEL_LINES; });
  s.within(place.x, place.y, place.width, place.height, () => {
    let y = place.y - hub.helpTop;
    for (let i = 0; i < lines.length; i += beside) {
      const row = lines.slice(i, i + beside);
      row.forEach((section, column) => section.forEach((line, at) => textLine(s, t, place.x + column * (width + HELP_GAP), y + at, width, line)));
      y += Math.max(...row.map((section) => section.length)) + 1;
    }
  });
}

function helpHeight(sections, beside) {
  let height = 0;
  for (let i = 0; i < sections.length; i += beside) height += Math.max(...sections.slice(i, i + beside).map((lines) => lines.length)) + 1;
  return height;
}

function helpLines(t, title, keys, width) {
  const lines = [[{ x: 0, text: title, look: { color: t.foreground, bold: true } }], [{ x: 0, text: "─".repeat(width), look: { color: t.border } }]];
  for (const [key, does] of keys) {
    const names = wrapped(key, HELP_KEY_WIDTH - 2), said = wrapped(does, width - HELP_KEY_WIDTH);
    for (let i = 0; i < Math.max(names.length, said.length); i++) {
      lines.push([{ x: 0, text: names[i] ?? "", look: { color: t.accent } }, { x: HELP_KEY_WIDTH, text: said[i] ?? "", look: { color: t.muted } }]);
    }
  }
  return lines.map((pieces) => ({ pieces, fill: null }));
}

function connectScreen(s, t, { x, y }, connecting) {
  s.text(x, y, "Not connected to Linear.", { color: t.foreground });
  s.text(x, y + 1, connecting ? "Waiting for you to authorize in the browser…" : "Press Enter to sign in to Linear in your browser.", { color: t.dim });
}

function message(s, t, { x, y, width }, text, color = t.dim) {
  wrapped(text, width).forEach((line, i) => s.text(x, y + i, line, { color }));
}

// The mode, what is asked for and typed, the keys that do something here, then what just happened.
function statusLine(s, t, hub, cx) {
  const y = s.rows - 1;
  const [typing, sign, mode] = [Boolean(hub.prompt.name), hub.sign(), hub.modeLabel()];
  const modeColor = typing ? t.working : t.accent;
  behind(s, EDGE, y, widthOf(mode), 8, CHIP_HEIGHT, modeColor, 5);
  // Rex lightens dark text on a dark cell, and doesn't count the card behind it.
  let x = s.text(EDGE, y, mode, { color: t.accent_foreground, back: modeColor, bold: true }) + 2;
  const said = hub.statusNote();
  const note = cut(said.text || hub.pending(), 70);
  const right = s.columns - EDGE - widthOf(note);
  s.text(right, y, note, { color: said.failed ? t.blocked : t.muted });
  if (sign) x = s.text(x, y, sign, { color: typing ? t.foreground : t.dim }) + 1;
  const hints = hub.hints();
  const hintsWidth = hints.reduce((sum, hint) => sum + widthOf(hint.join(" ")) + 2, 0);
  const inputWidth = typing ? Math.max(KEPT_FILTER_WIDTH, right - x - hintsWidth - 2) : sign ? KEPT_FILTER_WIDTH : 0;
  promptInput(s, t, x, y, inputWidth, hub.prompt.input, typing);
  s.onClick(x, y, inputWidth, () => hub.prompt.input.focus());
  s.within(0, y, right - 1, 1, () => hintLine(s, t, x + (inputWidth ? inputWidth + 2 : 1), y, hints));
}

// Its end is in view, where the cursor mostly is.
function promptInput(s, t, x, y, width, input, typing) {
  if (width === 0) return;
  const characters = [...input.value()];
  let from = 0;
  while (widthOf(characters.slice(from, input.at).join("")) > width - 1) from++;
  s.within(x, y, width, 1, () => s.text(x, y, characters.slice(from).join(""), { color: t.foreground }));
  if (typing) s.cursor = { x: x + widthOf(characters.slice(from, input.at).join("")), y };
}

function hintLine(s, t, x, y, hints) {
  for (const [key, does] of hints) {
    x = s.text(x, y, key, { color: t.accent }) + 1;
    x = s.text(x, y, does, { color: t.dim }) + 2;
  }
}
