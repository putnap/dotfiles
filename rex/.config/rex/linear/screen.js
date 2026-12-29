// One picture of the pane: text in cells, with cards and icons behind it, and what a click on it does. draw.js fills it, and
// printing it prints only what differs from the one before. Columns and lines count from 0.
import { card, icon } from "./pictures.js";

const letters = new Intl.Segmenter();
// What others wrote is shown here, and a terminal would obey the control characters in it.
const CONTROLS = /[\x00-\x1f\x7f-\x9f]/g;
const PLAIN = /^[\x20-\x7e]*$/;

export const widthOf = (text) => (PLAIN.test(text) ? text.length : Bun.stringWidth(text));

export function cut(text, width) {
  if (widthOf(text) <= width) return text;
  let shown = "";
  for (const { segment } of letters.segment(text)) {
    if (widthOf(shown + segment) > width - 1) break;
    shown += segment;
  }
  return width > 0 ? `${shown.trimEnd()}…` : "";
}

export class Screen {
  // cell: { width, height } in points. pointer: { x, y } of the mouse, null when it is elsewhere. background: null for the terminal's own.
  constructor({ columns, rows, cell, pointer, background }) {
    Object.assign(this, { columns, rows, cell, pointer, background });
    this.cells = Array.from({ length: rows }, () => []);
    this.pictures = [];
    this.clicks = [];
    this.wheels = [];
    this.cursor = null;
    this.view = { left: 0, top: 0, right: columns, bottom: rows };
  }

  // What `draw` puts outside of this part of the pane is left out.
  within(left, top, width, height, draw) {
    const before = this.view;
    this.view = { left: Math.max(left, before.left), top: Math.max(top, before.top), right: Math.min(left + width, before.right), bottom: Math.min(top + height, before.bottom) };
    draw();
    this.view = before;
  }

  shows(y) {
    return y >= this.view.top && y < this.view.bottom;
  }

  // look: { color, back, bold, italic, underline, strike }. Answers the column after the text.
  text(x, y, text, look) {
    for (const { segment } of letters.segment(text.replace(CONTROLS, ""))) {
      const width = widthOf(segment);
      if (width === 0) continue;
      if (this.shows(y) && x >= this.view.left && x + width <= this.view.right) {
        this.cells[y][x] = { letter: segment, look };
        if (width === 2) this.cells[y][x + 1] = { letter: "", look };
      }
      x += width;
    }
    return x;
  }

  // Edges in points; a card on a higher layer lies over the others. Only the lines it stands on count for the part of the pane drawn in: a card may reach a little out of it.
  card(left, top, right, bottom, color, radius, layer) {
    if (!this.shows(Math.floor((top + bottom) / 2 / this.cell.height))) return;
    this.pictures.push(card({ left, right, top: Math.max(0, top), bottom: Math.min(bottom, this.rows * this.cell.height), color, radius, layer }, this.cell));
  }

  icon(x, y, file, color, size) {
    if (this.shows(y) && x + 2 <= this.view.right) this.pictures.push(icon({ file, color, column: x, row: y, columns: 2, size }, this.cell));
  }

  image(picture) {
    this.pictures.push(picture);
  }

  points(x, y, width, height = 1) {
    return this.pointer !== null && this.pointer.x >= x && this.pointer.x < x + width && this.pointer.y >= y && this.pointer.y < y + height;
  }

  onClick(x, y, width, does) {
    if (this.shows(y)) this.clicks.push({ x, y, width, height: 1, does });
  }

  onWheel(x, y, width, height, does) {
    this.wheels.push({ x, y, width, height, does });
  }

  // The last one drawn there.
  clickAt(at) {
    return this.clicks.findLast((area) => isIn(area, at))?.does;
  }

  wheelAt(at) {
    return this.wheels.findLast((area) => isIn(area, at))?.does;
  }

  // What to print to go from `before` (null: a pane just cleared) to this. In one go (2026), so that no card shows without its text.
  print(before, pictures) {
    let printed = pictures.show(this.pictures);
    this.printed = this.cells.map((cells) => this.line(cells));
    this.printed.forEach((line, y) => { if (line !== before?.printed[y]) printed += `\x1b[${y + 1};1H${line}`; });
    const cursor = this.cursor ? `\x1b[${this.cursor.y + 1};${this.cursor.x + 1}H\x1b[?25h` : "\x1b[?25l";
    return `\x1b[?2026h${printed}${cursor}\x1b[?2026l`;
  }

  line(cells) {
    let line = "";
    let style = null;
    for (let x = 0; x < this.columns; x++) {
      const { letter, look } = cells[x] ?? { letter: " ", look: {} };
      const wanted = styleOf(look, this.background);
      if (wanted !== style) line += style = wanted;
      line += letter;
    }
    return `${line}\x1b[0m`;
  }
}

function isIn({ x, y, width, height }, at) {
  return at.x >= x && at.x < x + width && at.y >= y && at.y < y + height;
}

function styleOf({ color, back, bold, italic, underline, strike }, background) {
  const codes = [0];
  if (bold) codes.push(1);
  if (italic) codes.push(3);
  if (underline) codes.push(4);
  if (strike) codes.push(9);
  if (color) codes.push(`38;2;${channels(color)}`);
  if (back ?? background) codes.push(`48;2;${channels(back ?? background)}`);
  return `\x1b[${codes.join(";")}m`;
}

const channels = (hex) => [1, 3, 5].map((from) => parseInt(hex.slice(from, from + 2), 16)).join(";");
