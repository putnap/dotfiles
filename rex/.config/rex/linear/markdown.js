// Markdown as lines of a pane so many columns wide, in the look herdr's hub gives it. A line is { pieces: [{ x, text, look,
// href, isCode }], fill: the color behind all of it, or null }, and a table's first also { head: { columns, lines, color } }: its
// colored part, from the middle of this line down.
import { widthOf } from "./screen.js";

const BULLET = "•";
const INDENT = 2;
const NARROWEST_COLUMN = 6;

export function markdownLines(text, width, t) {
  const tree = Bun.markdown.react(text);
  return blocks(tree.props.children, width, { t, look: { color: t.muted } });
}

const isInline = (node) => typeof node === "string" || ["strong", "em", "code", "a", "del", "br", "img", "u"].includes(node.type);

// One under the other, with an empty line between those that aren't of one list.
function blocks(nodes, width, context) {
  const lines = [];
  for (const part of joined(nodes)) {
    const own = Array.isArray(part) ? wrap(runs(part, context.look, context.t), width) : (BLOCKS[part.type] ?? BLOCKS.p)(part.props, width, context);
    const isListInItem = context.inItem && (part.type === "ul" || part.type === "ol");
    if (lines.length && own.length && !isListInItem) lines.push(empty());
    lines.push(...own);
  }
  return lines;
}

// Text that stands beside blocks, as in a list's item, taken together.
function joined(nodes = []) {
  const parts = [];
  for (const node of nodes) {
    if (!isInline(node)) parts.push(node);
    else if (Array.isArray(parts.at(-1))) parts.at(-1).push(node);
    else parts.push([node]);
  }
  return parts.filter((part) => !Array.isArray(part) || part.some((node) => typeof node !== "string" || node.trim()));
}

// A terminal has one size of text, so a heading stands out by its color.
const heading = ({ children }, width, { t }) => wrap(runs(children, { color: t.foreground, bold: true }, t), width);

const BLOCKS = {
  p: ({ children }, width, context) => blocks(children, width, context),
  h1: heading, h2: heading, h3: heading, h4: heading, h5: heading, h6: heading,
  ul: ({ children }, width, context) => children.flatMap((item) => listItem(item, markOf(item), width, context)),
  ol: ({ children, start = 1 }, width, context) => children.flatMap((item, i) => listItem(item, `${start + i}.`, width, context)),
  blockquote: ({ children }, width, context) => blocks(children, width - 2, context).map((line) => beside(line, 2, piece(0, "│", { color: context.t.input }))),
  pre: ({ children }, width, { t }) => codeLines(children.join(""), width, t),
  hr: (_props, width, { t }) => [{ pieces: [piece(0, "─".repeat(width), { color: t.border })], fill: null }],
  table: ({ children }, width, context) => table(children.flatMap((part) => part.props.children), width, context),
};

function markOf({ props }) {
  if (props.checked === undefined) return BULLET;
  return props.checked ? "☑" : "☐";
}

function listItem({ props }, mark, width, context) {
  const indent = 1 + widthOf(mark) + 1;
  const lines = blocks(props.children, width - indent, { ...context, inItem: true });
  return (lines.length ? lines : [empty()]).map((line, i) => beside(line, indent, i === 0 ? piece(1, mark, context.look) : null));
}

function codeLines(text, width, t) {
  const lines = text.replace(/\n$/, "").replaceAll("\t", "  ").split("\n");
  return lines.flatMap((line) => broken(line, width - 2)).map((line) => ({ pieces: [piece(1, line, { color: t.muted })], fill: t.raised }));
}

// A line's text in pieces no wider than the pane.
function broken(text, width) {
  const pieces = [""];
  for (const letter of text) {
    if (widthOf(pieces.at(-1) + letter) > width) pieces.push("");
    pieces[pieces.length - 1] += letter;
  }
  return pieces;
}

const empty = () => ({ pieces: [], fill: null });
const piece = (x, text, look, more = {}) => ({ x, text, look, ...more });

// The line moved to the right, with something before it.
function beside(line, indent, before) {
  const moved = line.pieces.map((one) => ({ ...one, x: one.x + indent }));
  return { ...line, pieces: before ? [before, ...moved] : moved };
}

// ── text ─────────────────────────────────────────────────────────────────────

// { text, look, href, isCode } each; a break is { isBreak }.
function runs(nodes, look, t, href = null) {
  return (nodes ?? []).flatMap((node) => {
    if (typeof node === "string") return [{ text: node.replace(/\n/g, " "), look, href, isCode: false }];
    const { type, props } = node;
    if (type === "br") return [{ isBreak: true }];
    if (type === "code") return [{ text: props.children.join(""), look: { ...look, color: t.muted }, href, isCode: true }];
    if (type === "a") return linkRuns(props, look, t);
    if (type === "img") return [{ text: props.alt || "image", look: { ...look, color: t.accent, underline: true }, href: props.src, isCode: false }];
    return runs(props.children, { ...look, ...LOOKS[type] }, t, href);
  });
}

const LOOKS = { strong: { bold: true }, em: { italic: true }, del: { strike: true }, u: { underline: true } };

function linkRuns({ href, children }, look, t) {
  return runs(children, { ...look, color: t.accent, underline: true }, t, href);
}

// Words on lines no wider than that. A word may be of several runs, as "**bold**," is.
function wrap(all, width) {
  const lines = [empty()];
  let x = 0, spaceBefore = null;
  const newLine = () => { lines.push(empty()); x = 0; spaceBefore = null; };
  for (const word of wordsOf(all)) {
    if (word.isBreak) { newLine(); continue; }
    if (word.isSpace) { if (x > 0) spaceBefore = word.parts[0]; continue; }
    const wide = word.parts.reduce((sum, part) => sum + widthOf(part.text), 0);
    if (x > 0 && x + (spaceBefore ? 1 : 0) + wide > width) newLine();
    if (spaceBefore) x = put(lines.at(-1), x, { ...spaceBefore, text: " " });
    spaceBefore = null;
    for (const part of word.parts) for (const [i, text] of broken(part.text, Math.max(1, width)).entries()) {
      if (i > 0 || x + widthOf(text) > width && x > 0) newLine();
      x = put(lines.at(-1), x, { ...part, text });
    }
  }
  return lines;
}

function wordsOf(all) {
  const words = [];
  for (const run of all) {
    if (run.isBreak) { words.push(run); continue; }
    for (const text of run.text.split(/(\s+)/).filter(Boolean)) {
      const isSpace = /^\s/.test(text);
      const before = words.at(-1);
      if (before && !before.isBreak && before.isSpace === isSpace) before.parts.push({ ...run, text });
      else words.push({ isSpace, parts: [{ ...run, text }] });
    }
  }
  return words;
}

// Next to a piece of the same run it becomes one with it.
function put(line, x, { text, look, href, isCode }) {
  const before = line.pieces.at(-1);
  if (before && before.look === look && before.href === href && before.isCode === isCode && before.x + widthOf(before.text) === x) before.text += text;
  else line.pieces.push(piece(x, text, look, { href, isCode }));
  return x + widthOf(text);
}

// ── tables ───────────────────────────────────────────────────────────────────

function table(rows, width, { t, look }) {
  const cells = rows.map((row) => row.props.children.map((cell) => runs(cell.props.children, cell.type === "th" ? { color: t.foreground, bold: true } : look, t)));
  const widths = columnWidths(cells, width);
  const edge = (left, middle, right) => ({ pieces: [piece(0, left + widths.map((wide) => "─".repeat(wide + INDENT)).join(middle) + right, { color: t.border })], fill: null });
  const [names, ...rest] = cells.map((row) => tableRow(row, widths, t));
  const head = { columns: widths.reduce((sum, wide) => sum + wide + INDENT + 1, 0), lines: names.length + 1, color: t.raised };
  const lines = [{ ...edge("┌", "┬", "┐"), head }, ...names];
  for (const row of rest) lines.push(edge("├", "┼", "┤"), ...row);
  return [...lines, edge("└", "┴", "┘")];
}

function tableRow(row, widths, t) {
  const wrapped = widths.map((wide, i) => wrap(row[i] ?? [], wide));
  const height = Math.max(...wrapped.map((lines) => lines.length));
  return Array.from({ length: height }, (_, y) => {
    const pieces = [];
    let x = 0;
    widths.forEach((wide, i) => {
      pieces.push(piece(x, "│", { color: t.border }));
      for (const one of wrapped[i][y]?.pieces ?? []) pieces.push({ ...one, x: one.x + x + INDENT });
      x += wide + INDENT + 1;
    });
    return { pieces: [...pieces, piece(x, "│", { color: t.border })], fill: null };
  });
}

// As wide as their text; when that is too much for the pane, the widest give way first.
function columnWidths(cells, width) {
  const count = Math.max(...cells.map((row) => row.length));
  const widths = Array.from({ length: count }, (_, i) => Math.max(1, ...cells.map((row) => (row[i] ?? []).reduce((sum, run) => sum + widthOf(run.text ?? ""), 0))));
  let over = widths.reduce((sum, wide) => sum + wide + INDENT + 1, 1) - width;
  while (over > 0 && Math.max(...widths) > NARROWEST_COLUMN) {
    widths[widths.indexOf(Math.max(...widths))]--;
    over--;
  }
  return widths;
}
