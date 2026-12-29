// herdr-app's icons (small SVG files of circles, rectangles and paths) as pixels, in the color they are asked in.
// Each part becomes lines of points; a pixel is inked by its distance to them, or by lying inside them.
import { readFileSync } from "node:fs";

const PART = /<(circle|rect|path)\b([^>]*)>/g;
// A curve is this many straight lines.
const STEPS = 24;
// A filled part is tried at this many places across and down a pixel.
const TRIES = 4;

const parts = new Map(); // file -> its view box and parts, read once

// RGBA of the icon drawn `size` points wide in a field of width by height points, `scale` pixels to a point.
export function iconPixels(file, color, size, width, height, scale) {
  if (!parts.has(file)) parts.set(file, read(readFileSync(file, "utf8")));
  const { box, shapes } = parts.get(file);
  const zoom = (size / box) * scale;
  const [left, top] = [((width - size) / 2) * scale, ((height - size) / 2) * scale];
  const [columns, rows] = [Math.round(width * scale), Math.round(height * scale)];
  const pixels = Buffer.alloc(columns * rows * 4);
  for (let y = 0; y < rows; y++) for (let x = 0; x < columns; x++) {
    const at = [(x + 0.5 - left) / zoom, (y + 0.5 - top) / zoom];
    for (const shape of shapes) paint(pixels, (y * columns + x) * 4, shape, at, color, zoom);
  }
  return pixels;
}

function paint(pixels, offset, shape, at, color, zoom) {
  if (shape.fill) blend(pixels, offset, inkOf(shape.fill, color), shape.opacity * insideShare(shape.lines, at, 1 / zoom));
  if (shape.stroke) blend(pixels, offset, inkOf(shape.stroke, color), shape.opacity * Math.max(0, Math.min(1, 0.5 - (distanceTo(shape.dashes, at) - shape.width / 2) * zoom)));
}

function inkOf(paint, color) {
  if (paint === "currentColor") return rgb(color);
  return rgb(paint.length === 4 ? `#${[...paint.slice(1)].map((digit) => digit + digit).join("")}` : paint);
}

export function rgb(hex) {
  return [1, 3, 5].map((from) => parseInt(hex.slice(from, from + 2), 16));
}

// One color over what is there.
function blend(pixels, offset, ink, share) {
  if (share <= 0) return;
  const under = (pixels[offset + 3] / 255) * (1 - share);
  const both = share + under;
  for (let i = 0; i < 3; i++) pixels[offset + i] = Math.round((ink[i] * share + pixels[offset + i] * under) / both);
  pixels[offset + 3] = Math.round(both * 255);
}

function read(text) {
  const drawing = attributes(/<svg\b([^>]*)>/.exec(text)[1]);
  const shapes = [...text.matchAll(PART)].map(([, kind, own]) => shapeOf(kind, { ...drawing, width: null, height: null, ...attributes(own) }));
  return { box: Number(drawing.viewBox.split(" ")[2]), shapes };
}

function attributes(text) {
  return Object.fromEntries([...text.matchAll(/([\w-]+)="([^"]*)"/g)].map(([, name, value]) => [name, value]));
}

function shapeOf(kind, given) {
  const lines = LINES[kind](given);
  const dash = given["stroke-dasharray"]?.split(/[ ,]+/).map(Number);
  return {
    lines, dashes: dash ? lines.flatMap((line) => dashed(line, dash)) : lines, width: Number(given["stroke-width"] ?? 1), opacity: Number(given.opacity ?? 1),
    fill: given.fill === "none" ? null : given.fill ?? "#000000", stroke: given.stroke && given.stroke !== "none" ? given.stroke : null,
  };
}

// Each kind of part as lines, a line being a list of [x, y].
const LINES = {
  circle: ({ cx, cy, r }) => [turn(Number(cx), Number(cy), Number(r), 0, 2 * Math.PI, STEPS * 2)],
  rect: ({ x, y, width, height, rx = 0 }) => [roundedBox(Number(x), Number(y), Number(width), Number(height), Number(rx))],
  path: ({ d }) => pathLines(d),
};

function turn(x, y, radius, from, to, steps = STEPS) {
  return Array.from({ length: steps + 1 }, (_, i) => from + ((to - from) * i) / steps).map((angle) => [x + radius * Math.cos(angle), y + radius * Math.sin(angle)]);
}

function roundedBox(x, y, width, height, radius) {
  const [right, bottom, quarter] = [x + width - radius, y + height - radius, Math.PI / 2];
  const corners = [turn(x + radius, y + radius, radius, 2 * quarter, 3 * quarter), turn(right, y + radius, radius, 3 * quarter, 4 * quarter), turn(right, bottom, radius, 0, quarter), turn(x + radius, bottom, radius, quarter, 2 * quarter)].flat();
  return [...corners, corners[0]];
}

const NUMBERS_OF = { M: 2, L: 2, H: 1, V: 1, A: 7, Z: 0 };

function pathLines(d) {
  const lines = [];
  let at = [0, 0];
  for (const [, letter, rest] of d.matchAll(/([a-zA-Z])([^a-zA-Z]*)/g)) {
    const kind = letter.toUpperCase();
    if (!(kind in NUMBERS_OF)) throw new Error(`an icon's path has ${letter}, which svg.js can't draw`);
    const numbers = kind === "A" ? arcNumbers(rest) : (rest.match(/-?\d*\.?\d+/g) ?? []).map(Number);
    const isRelative = letter !== kind;
    for (let i = 0; i === 0 || i < numbers.length; i += NUMBERS_OF[kind] || 1) {
      const from = isRelative ? at : [0, 0];
      const given = numbers.slice(i, i + NUMBERS_OF[kind]);
      if (kind === "Z") { lines.at(-1).push(lines.at(-1)[0]); at = lines.at(-1)[0]; continue; }
      const to = kind === "H" ? [from[0] + given[0], at[1]] : kind === "V" ? [at[0], from[1] + given[0]] : [from[0] + given.at(-2), from[1] + given.at(-1)];
      // After a move, more numbers are lines.
      if (kind === "M" && i === 0) lines.push([to]);
      else if (kind === "A") lines.at(-1).push(...arc(at, to, given[0], given[3], given[4]));
      else lines.at(-1).push(to);
      at = to;
    }
  }
  return lines;
}

// An arc's two flags may stand against the number after them.
function arcNumbers(text) {
  return [...text.matchAll(/(-?[\d.]+)[ ,]*(-?[\d.]+)[ ,]*(-?[\d.]+)[ ,]*([01])[ ,]*([01])[ ,]*(-?\d*\.?\d+)[ ,]*(-?\d*\.?\d+)/g)].flatMap((found) => found.slice(1).map(Number));
}

// A circle's part from one point to another: the longer way round or not, clockwise or not.
function arc([x1, y1], [x2, y2], radius, isLong, isClockwise) {
  const half = Math.hypot(x2 - x1, y2 - y1) / 2;
  const r = Math.max(radius, half);
  const away = Math.sqrt(r * r - half * half) * (isLong === isClockwise ? -1 : 1);
  const center = [(x1 + x2) / 2 - (away * (y2 - y1)) / (2 * half), (y1 + y2) / 2 + (away * (x2 - x1)) / (2 * half)];
  const from = Math.atan2(y1 - center[1], x1 - center[0]);
  let to = Math.atan2(y2 - center[1], x2 - center[0]);
  if (isClockwise && to < from) to += 2 * Math.PI;
  if (!isClockwise && to > from) to -= 2 * Math.PI;
  return turn(center[0], center[1], r, from, to);
}

function dashed(line, [on, off]) {
  const dashes = [];
  let gone = 0;
  for (let i = 1; i < line.length; i++) {
    const length = Math.hypot(line[i][0] - line[i - 1][0], line[i][1] - line[i - 1][1]);
    if (gone % (on + off) < on) {
      if (dashes.at(-1)?.at(-1) !== line[i - 1]) dashes.push([line[i - 1]]);
      dashes.at(-1).push(line[i]);
    }
    gone += length;
  }
  return dashes;
}

function distanceTo(lines, at) {
  let nearest = Infinity;
  for (const line of lines) for (let i = 1; i < line.length; i++) nearest = Math.min(nearest, distanceToStep(at, line[i - 1], line[i]));
  return nearest;
}

function distanceToStep([x, y], [x1, y1], [x2, y2]) {
  const [across, down] = [x2 - x1, y2 - y1];
  const along = Math.max(0, Math.min(1, ((x - x1) * across + (y - y1) * down) / (across ** 2 + down ** 2 || 1)));
  return Math.hypot(x - x1 - along * across, y - y1 - along * down);
}

function insideShare(lines, [x, y], pixel) {
  let inside = 0;
  for (let i = 0; i < TRIES; i++) for (let j = 0; j < TRIES; j++) {
    const at = [x + ((i + 0.5) / TRIES - 0.5) * pixel, y + ((j + 0.5) / TRIES - 0.5) * pixel];
    if (lines.some((line) => isInside(line, at))) inside++;
  }
  return inside / TRIES ** 2;
}

function isInside(line, [x, y]) {
  let inside = false;
  for (let i = 0, j = line.length - 1; i < line.length; j = i++) {
    const [[x1, y1], [x2, y2]] = [line[i], line[j]];
    if (y1 > y !== y2 > y && x < ((x2 - x1) * (y - y1)) / (y2 - y1) + x1) inside = !inside;
  }
  return inside;
}
