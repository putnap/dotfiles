// The pictures behind and between the text (Kitty's graphics protocol), as tree/cards.pl has them: rounded cards, icons,
// and the images of an issue. The terminal keeps each picture it was sent, so one is sent once and then only placed.
import { deflateSync } from "node:zlib";
import { iconPixels, rgb } from "./svg.js";

// For a sharp edge on a Retina screen.
const PIXELS = 2;
const LONGEST_PART = 4096;
const LAYERS = 10;
// Over any card.
const ICONS = 5;

export class Pictures {
  constructor() {
    this.forget();
  }

  // What to print when the terminal should have none left.
  forget() {
    this.sent = new Map(); // a picture's name -> its number
    this.placed = new Map(); // a placement's name -> { picture, number }
    this.placements = 0;
    return graphics("a=d,d=A");
  }

  // What to print so that these show and no others. Each: { name = what it looks like, column, row, columns, rows, data(): how
  // it is sent, part: the piece of an image that shows, layer: one with a higher number lies over the others }.
  show(wanted) {
    const names = new Map(wanted.map((one) => [[one.name, one.column, one.row, one.columns, one.rows, one.part ?? "", one.layer].join(" "), one]));
    let printed = "";
    for (const [name, { picture, number }] of this.placed) {
      if (names.has(name)) continue;
      printed += graphics(`a=d,d=i,i=${picture},p=${number}`);
      this.placed.delete(name);
    }
    for (const [name, one] of names) if (!this.placed.has(name)) printed += this.place(name, one);
    return printed;
  }

  // Every layer is below the text (z), and the cursor stays (C).
  place(name, one) {
    let printed = "";
    if (!this.sent.has(one.name)) {
      this.sent.set(one.name, this.sent.size + 1);
      printed = send(this.sent.get(one.name), one.data());
    }
    const [picture, number] = [this.sent.get(one.name), ++this.placements];
    this.placed.set(name, { picture, number });
    return `${printed}\x1b[${one.row + 1};${one.column + 1}H${graphics(`a=p,i=${picture},p=${number},c=${one.columns},r=${one.rows},z=${one.layer - LAYERS},C=1${one.part ? `,${one.part}` : ""}`)}`;
  }
}

// A card from its edges in points, in the cells it covers. cell: { width, height } in points.
export function card({ left, top, right, bottom, color, radius, layer }, cell) {
  const [column, row] = [Math.floor(left / cell.width), Math.floor(top / cell.height)];
  const [columns, rows] = [Math.ceil(right / cell.width) - column, Math.ceil(bottom / cell.height) - row];
  const edges = [left - column * cell.width, top - row * cell.height, right - column * cell.width, bottom - row * cell.height];
  const size = [columns * cell.width, rows * cell.height];
  return { name: `card ${color} ${radius} ${size} ${edges}`, column, row, columns, rows, layer, data: () => pixels(size, cardPixels(size, edges, color, radius)) };
}

// An icon `size` points wide in the middle of its cells.
export function icon({ file, color, column, row, columns, size }, cell) {
  const field = [columns * cell.width, cell.height];
  return { name: `icon ${file} ${color} ${size} ${field}`, column, row, columns, rows: 1, layer: ICONS, data: () => pixels(field, iconPixels(file, color, size, ...field, PIXELS)) };
}

function pixels([width, height], data) {
  return { about: `f=32,o=z,s=${Math.round(width * PIXELS)},v=${Math.round(height * PIXELS)}`, bytes: deflateSync(data) };
}

function send(number, { about, bytes }) {
  const parts = bytes.toString("base64").match(new RegExp(`.{1,${LONGEST_PART}}`, "g"));
  return parts.map((part, i) => graphics(`${i === 0 ? `a=t,${about},i=${number},` : ""}m=${i < parts.length - 1 ? 1 : 0}`, part)).join("");
}

// q=2: the terminal answers nothing, which would arrive as typed keys.
function graphics(about, data) {
  return `\x1b_Gq=2,${about}${data === undefined ? "" : `;${data}`}\x1b\\`;
}

function cardPixels([width, height], edges, color, radius) {
  const [columns, rows] = [Math.round(width * PIXELS), Math.round(height * PIXELS)];
  const [left, top, right, bottom] = edges.map((edge) => Math.round(edge * PIXELS));
  const round = radius * PIXELS;
  const lineAt = new Map(); // how deep below its nearest edge -> a line of the card
  const data = Buffer.alloc(columns * rows * 4);
  for (let y = top; y < bottom; y++) {
    const depth = Math.min(y - top, bottom - 1 - y, round);
    if (!lineAt.has(depth)) lineAt.set(depth, cardLine(columns, left, right, depth, rgb(color), round));
    lineAt.get(depth).copy(data, y * columns * 4);
  }
  return data;
}

function cardLine(columns, left, right, depth, ink, round) {
  const line = Buffer.alloc(columns * 4);
  for (let x = left; x < right; x++) line.set([...ink, Math.round(255 * covered(round, Math.min(x - left, right - 1 - x), depth))], x * 4);
  return line;
}

// How much of a corner's pixel the card covers, 0 to 1.
function covered(round, x, y) {
  if (x >= round || y >= round) return 1;
  return Math.max(0, Math.min(1, round + 0.5 - Math.hypot(round - x - 0.5, round - y - 0.5)));
}
