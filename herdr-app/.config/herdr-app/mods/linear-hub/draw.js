// What the hub draws, as functions of the theme and plain data. Nothing here keeps state:
// main.js decides what is shown and hands in what a click does.

import { div, image, svg } from "gpui-kit";
import { v_flex, h_flex, Input, TextView } from "gpui-base";
import { appHome } from "herdr";
import { BLOCK_GAP } from "./scroller.js";

export const ROW_H = 30;
export const HEADING_H = 30;
// The list's share of the dialog; the document beside it has the rest.
const LIST_SHARE = "55%";
// However wide the window, the hub is no wider than this.
const MAX_WIDTH = 2000;
const KEY_W = 78;
// A column's header: a view chip's height, the same for the list and the preview so they line up.
const COLUMN_HEADER_H = 26;
// Linear's priorities (1 urgent to 4 low) as its icons: a filled square, then three bars to one.
const PRIORITY_ICONS = { 1: "priority-urgent", 2: "priority-high", 3: "priority-medium", 4: "priority-low" };
const PRIORITY_W = 14;
// Linear's status icons, from the Linear mod, by a status's type (an issue's state or a
// project's status): a ring that fills as it goes.
const STATUS_ICONS = { triage: "lin-triage", backlog: "lin-backlog", unstarted: "lin-todo", planned: "lin-todo", started: "lin-prog", paused: "lin-backlog", completed: "lin-done", canceled: "lin-canceled", duplicate: "lin-canceled" };
const ICON_W = 14;
const KEPT_FILTER_W = 180;
const HELP_CARD_W = 440;
const HELP_CARD_MAX_W = 620;
const HELP_KEY_W = 130;
const PROPERTY_LABEL_W = 56;
const WORK_W = 560;
// The tree sidebar's flat braille spinner (mods/tree), so loading looks the same everywhere.
// Mods can't share files, so each one that shows loading keeps a copy.
const SPINNER_FRAMES = ["⣤⣀⣀", "⣀⣤⣀", "⣀⣀⣤", "⣀⣤⣀"];
const SPINNER_MS = 220;

// The hub's own frame, centered in its overlay: the overlay is a share of the window, which on
// a very wide screen is more than the hub wants.
export function frame(t, hub) {
  return h_flex().size_full().justify_center()
    .child(hub.h_full().w_full().max_w(MAX_WIDTH).p(12).gap(8).rounded(10).border_1().border_color(t.border).bg(t.popover).shadow_lg().text_size(13));
}

export function tabBar(t, tabs, active, counts, loading, onPick) {
  return h_flex().flex_none().gap(4).items_center()
    .children(tabs.map((tab, i) => pill(t, `tab-${tab.id}`, tabLabel(t, i + 1, tab.label, counts[i]), i === active, (cx) => onPick(i, cx))))
    .child(div().flex_1())
    .when(loading, (el) => el.child(div().flex_none().text_size(11.5).text_color(t.working).frames(SPINNER_FRAMES, SPINNER_MS)));
}

// A tab's name after the digit that goes to it, lit as the hints' keys are, and before
// what it counts (null: nothing).
function tabLabel(t, digit, name, count) {
  return h_flex().gap(8).items_center()
    .child(div().text_color(t.accent).child(String(digit)))
    .child(name)
    .when(count != null, (el) => el.child(div().pl(4).child(count)));
}

// Linear's saved views as chips, the chosen one lit.
export function viewChips(t, views, activeId, onPick) {
  return h_flex().flex_none().gap(4)
    .children(views.map((view, i) => pill(t, `view-${view.id ?? "home"}`, view.name, view.id === activeId, (cx) => onPick(i, cx)).text_size(12)));
}

// The list with its header above it.
export function listColumn(header, list) {
  return v_flex().flex_1().min_w(0).min_h(0).child(header).child(list);
}

// The list's header, as tall on every tab so moving between tabs doesn't move the list:
// `title` is view chips, a breadcrumb or the list's name.
export function listHeader(title) {
  return h_flex().flex_none().h(COLUMN_HEADER_H).min_w(0).items_center().overflow_hidden().child(title);
}

// The preview's column with nothing chosen, kept so the list doesn't widen when a filter
// matches nothing.
export function emptyPreview() {
  return div().flex_1();
}

// The name of a list with no views to choose from.
export function listName(t, name) {
  return div().min_w(0).truncate().px(8).text_size(12).text_color(t.muted).child(name);
}


// Where a drilled list is: the tab, then each thing opened from it.
export function breadcrumb(t, titles) {
  const last = titles.length - 1;
  return h_flex().flex_none().gap(6).items_center().text_size(12)
    .children(titles.flatMap((title, i) => [
      div().flex_none().text_color(t.dim).child(i === 0 ? "‹" : "/"),
      div().min_w(0).truncate().text_color(i === last ? t.foreground : t.muted).child(title),
    ]));
}

export function heading(t, entry) {
  return h_flex().h(HEADING_H).px(8).pb(4).gap(8).items_end().text_size(11.5)
    .child(div().text_color(t.muted).child(entry.heading))
    .child(div().text_color(t.dim).child(String(entry.count)));
}

// One row. `look` is { chosen, selected, marks }: under the cursor, inside a visual selection,
// and what is under way for it in herdr ([{ text, tone }]).
export function rowLine(t, row, look) {
  return h_flex().h(ROW_H).px(8).gap(10).items_center().rounded(6)
    .when(look.selected, (el) => el.bg(t.raised))
    .when(look.chosen, (el) => el.bg(t.selected))
    .child(rowMark(t, row))
    .when(row.kind !== "fold", (el) => el.child(div().flex_none().w(KEY_W).truncate().text_size(12).text_color(t.muted).child(row.key)))
    .child(div().flex_1().min_w(0).truncate().text_color(row.kind === "fold" ? t.muted : t.foreground).child(row.title))
    .children(look.marks.map((mark) => div().flex_none().px(6).h(18).rounded(5).flex().items_center().bg(t.raised).text_size(11).text_color(toneOf(t, mark.tone)).child(mark.text)))
    .child(div().flex_none().max_w(260).truncate().text_size(11.5).text_color(t.dim).child(row.detail ?? ""))
    .when(row.kind === "issue" || row.kind === "project", (el) => el.child(prioritySlot(t, (row.issue ?? row.project).priority)));
}

// A document (documents.js): its facts as the column's header, then its text from block
// `scroll.from` on. Scrolling
// by key is choosing that block (scroll.js), which needs each block's height and the pane's:
// `scroll.measureBlock` and `scroll.measurePane` are told them.
export function documentView(t, doc, scroll, onLink) {
  const from = scroll.from;
  return v_flex().flex_1().min_w(0).min_h(0).gap(10)
    .child(h_flex().flex_none().h(COLUMN_HEADER_H).gap(10).items_center().overflow_hidden().text_size(12.5)
      .children(doc.facts.map((fact) => factView(t, fact))))
    .child(div().flex_none().text_size(16).font_semibold().text_color(t.foreground).child(doc.title))
    .when(doc.tags.length > 0, (el) => el.child(h_flex().flex_none().gap(8).flex_wrap().items_center().text_size(12).children(doc.tags.map((tag) => tagChip(t, tag)))))
    .when(doc.properties.length > 0, (el) => el.child(propertiesView(t, doc.properties)))
    .child(div().flex_none().h(1).bg(t.border))
    .child(v_flex().id(`doc-${doc.id}-${from}`).flex_1().min_h(0).gap(BLOCK_GAP).overflow_y_scrollbar().pr(8)
      .on_size_change((size, cx) => scroll.measurePane(size.height, cx))
      .when(doc.loading, (el) => el.child(message(t, "Loading…")))
      .when(!doc.loading && doc.blocks.length === 0 && Boolean(doc.empty), (el) => el.child(message(t, doc.empty)))
      .children(doc.blocks.slice(from).map((block, i) => div().id(`block-${doc.id}-${from + i}`).flex_none()
        .on_size_change((size, cx) => scroll.measureBlock(from + i, size.height, cx))
        .child(blockView(t, block, `text-${doc.id}-${from + i}`, onLink)))));
}

function factView(t, fact) {
  return h_flex().flex_none().gap(6).items_center()
    .when(Boolean(fact.status), (el) => el.child(statusIcon(t, fact.status)))
    .when(Boolean(fact.priority), (el) => el.child(prioritySlot(t, fact.priority)))
    .when(Boolean(fact.icon), (el) => el.child(modIcon(fact.icon, toneOf(t, fact.tone))))
    .child(div().text_color(fact.status ? t.foreground : toneOf(t, fact.tone)).child(fact.text));
}

// The list with the chosen row's document beside it; the line between them is lit while the
// document is the one being read.
export function split(t, list, preview, reading) {
  return h_flex().flex_1().min_h(0).gap(12).items_stretch()
    .child(v_flex().flex_none().w(LIST_SHARE).min_h(0).child(list))
    .child(div().flex_none().w(reading ? 2 : 1).bg(reading ? t.accent : t.border))
    .child(v_flex().flex_1().min_w(0).min_h(0).child(preview));
}

// What w is doing: its title, then its steps, ticked when done and the one under way spinning.
export function workView(t, work) {
  const current = work.steps.findIndex((step) => !step.done);
  return v_flex().flex_1().items_center().justify_center()
    .child(v_flex().max_w(WORK_W).gap(14)
      .child(div().text_size(15).font_semibold().text_color(t.foreground).truncate().child(work.title))
      .child(v_flex().gap(10).children(work.steps.map((step, i) => stepLine(t, step, i === current)))));
}

function stepLine(t, step, current) {
  return h_flex().gap(10).items_center()
    .child(stepMark(t, step, current))
    .child(div().text_color(step.done || current ? t.foreground : t.dim).child(step.text));
}

function stepMark(t, step, current) {
  if (step.done) return modIcon("linear/icons/check", t.done);
  if (current) return div().flex_none().text_color(t.working).frames(SPINNER_FRAMES, SPINNER_MS);
  return modIcon("linear/icons/idle", t.dim);
}

export function menuBox(t, menu) {
  return v_flex().flex_1().min_h(0).gap(2)
    .child(div().px(8).pb(6).text_size(12).text_color(t.muted).child(menu.title))
    .children(menu.items.map((item, i) => h_flex().h(ROW_H).px(8).gap(10).items_center().rounded(6)
      .when(i === menu.at, (el) => el.bg(t.selected))
      .child(div().flex_none().w(14).text_size(11.5).text_color(t.dim).child(i < 9 ? String(i + 1) : ""))
      .child(item.status ? statusIcon(t, item.status) : dot(t.dim))
      .child(div().flex_1().truncate().text_color(t.foreground).child(item.label))
      .child(div().flex_none().text_size(11.5).text_color(t.dim).child(item.current ? "current" : ""))));
}

// The keys, a card per section, as many side by side as the hub is wide.
export function helpScreen(t, sections) {
  if (sections.length === 0) return message(t, "No key matches.");
  return h_flex().id("help").flex_1().min_h(0).p(8).gap(28).flex_wrap().items_start().content_start().overflow_y_scrollbar()
    .children(sections.map(([title, keys]) => v_flex().flex_1().min_w(HELP_CARD_W).max_w(HELP_CARD_MAX_W).gap(5)
      .child(div().pb(4).border_b_1().border_color(t.border).text_size(12).font_semibold().text_color(t.foreground).child(title))
      .children(keys.map(([key, does]) => h_flex().gap(12).items_start()
        .child(div().flex_none().w(HELP_KEY_W).text_color(t.accent).child(key))
        .child(div().flex_1().min_w(0).text_color(t.muted).child(does))))));
}

export function connectScreen(t, connecting) {
  const line = connecting ? "Waiting for you to authorize in the browser…" : "Press Enter to sign in to Linear in your browser.";
  return v_flex().flex_1().gap(6).px(8).py(10)
    .child(div().text_color(t.foreground).child("Not connected to Linear."))
    .child(div().text_size(12.5).text_color(t.dim).child(line));
}

// Fills the body like a list does, so the status line stays at the bottom.
export function message(t, text) {
  return div().flex_1().min_h(0).px(8).py(10).text_size(12.5).text_color(t.dim).child(text);
}

// Vim's bottom line: the mode, the prompt as its command line (`sign` is what it asks for: /
// or :), the keys that do something here ([[key, what it does]]), then what just happened,
// or the command still being typed (`pending`).
export function statusLine(t, mode, sign, input, typing, hints, note, pending) {
  return h_flex().flex_none().h(28).gap(10).items_center()
    .child(div().flex_none().px(8).h(20).rounded(5).flex().items_center().text_size(10.5).font_semibold()
      .bg(typing ? t.working : t.accent).text_color(t.accent_foreground).child(mode))
    .child(div().flex_none().text_color(typing ? t.foreground : t.dim).child(sign))
    .child(promptInput(t, input, typing, Boolean(sign)))
    .child(hintLine(t, hints, !typing))
    .child(div().flex_none().max_w(560).truncate().text_size(11.5).text_color(note.failed ? t.blocked : t.muted).child(note.text || pending));
}

// The prompt's input: the line's free width while it is typed in, room for a kept filter
// after, none when it is empty. Always drawn, so it is there to take the keyboard.
function promptInput(t, input, typing, kept) {
  const line = Input.new(input).h_full().text_size(13).text_color(t.foreground);
  if (typing) return line.flex_1();
  return line.flex_none().w(kept ? KEPT_FILTER_W : 0);
}

// The hints fill the line (`wide`) unless the prompt is being typed in; what doesn't fit is cut.
function hintLine(t, hints, wide) {
  return h_flex().min_w(0).gap(16).items_center().overflow_hidden().text_size(11.5)
    .when(wide, (el) => el.flex_1())
    .when(!wide, (el) => el.flex_none())
    .children(hints.map(([key, does]) => h_flex().flex_none().gap(6)
      .child(div().text_color(t.accent).child(key))
      .child(div().text_color(t.dim).child(does))));
}

// A saved image at its own size, shrunk to the pane when wider; else markdown.
function blockView(t, block, id, onLink) {
  if (block.image) return image(fromAppFolder(block.image)).flex_none().max_w("100%").rounded(6);
  return TextView.markdown(id, block.markdown).selectable(true).text_size(13).text_color(t.muted).on_link_click(onLink);
}

// image() resolves a path against the app's folder, so a file saved inside it is named from
// there.
function fromAppFolder(path) {
  return path.slice(appHome().length + 1);
}

function pill(t, id, label, active, onClick) {
  return div().id(id).flex_none().px(10).h(26).rounded(7).flex().items_center().cursor_pointer()
    .text_color(active ? t.foreground : t.muted)
    .when(active, (el) => el.bg(t.raised))
    .hover((el) => el.bg(t.hover))
    .on_click((_e, cx) => onClick(cx))
    .child(label);
}

// A document's properties as labelled rows: a dim label, then its values, each in its tone.
function propertiesView(t, properties) {
  return v_flex().flex_none().gap(4).text_size(12.5)
    .children(properties.map((row) => h_flex().gap(12).items_start()
      .child(div().flex_none().w(PROPERTY_LABEL_W).text_color(t.dim).child(row.label))
      .child(h_flex().flex_1().min_w(0).gap_x(14).gap_y(2).flex_wrap()
        .children(row.values.map((value) => h_flex().min_w(0).gap(5).items_center().text_color(t[value.tone])
          .when(Boolean(value.icon), (el) => el.child(modIcon(value.icon, t[value.tone])))
          .child(div().min_w(0).truncate().child(value.text)))))));
}

function tagChip(t, tag) {
  return h_flex().flex_none().max_w(360).h(22).px(8).gap(6).items_center().rounded(6).bg(t.raised)
    .when(Boolean(tag.color), (el) => el.child(dot(tag.color)))
    .child(div().min_w(0).truncate().text_color(toneOf(t, tag.tone)).child(tag.text));
}

// An issue's priority as its icon, in a slot as wide with none, so the rows line up.
function prioritySlot(t, priority) {
  const icon = PRIORITY_ICONS[priority];
  return div().flex_none().w(PRIORITY_W).h(PRIORITY_W)
    .when(Boolean(icon), (el) => el.child(svg(`mods/linear-hub/icons/${icon}.svg`).size(PRIORITY_W).text_color(priority === 1 ? t.blocked : t.muted)));
}

// What leads a row: a fold's arrow, an issue's or a project's status, a pull request's
// state icon, else its colour's dot.
function rowMark(t, row) {
  const status = statusOf(row);
  if (row.kind === "fold") return div().flex_none().w(8).text_size(11).text_color(t.muted).child("▸");
  if (status) return statusIcon(t, status);
  if (row.icon) return modIcon(row.icon, colorOf(t, row));
  return dot(colorOf(t, row));
}

function statusOf(row) {
  return row.issue?.state ?? row.project?.status ?? null;
}

// A status ({ name, type, color }) as Linear's icon in its colour; a started one named for
// review is nearly full, as Linear draws In Review.
function statusIcon(t, status) {
  const name = status.type === "started" && /review/i.test(status.name) ? "lin-review" : STATUS_ICONS[status.type] ?? "lin-todo";
  return modIcon(`linear/icons/${name}`, status.color ?? t.dim);
}

// An icon under the app's mods folder (`icon`: its path, without .svg), in `color`.
function modIcon(icon, color) {
  return svg(`mods/${icon}.svg`).flex_none().size(ICON_W).text_color(color);
}

function dot(color) {
  return div().flex_none().w(8).h(8).rounded_full().bg(color);
}

// A row's own color (Linear's), else its tone's, else none to speak of.
function colorOf(t, row) {
  return row.color ?? (row.tone ? toneOf(t, row.tone) : t.dim);
}

// A tone is the name of a theme color: "working", "blocked", "done", "accent"; none is muted.
function toneOf(t, tone) {
  return tone ? t[tone] : t.muted;
}
