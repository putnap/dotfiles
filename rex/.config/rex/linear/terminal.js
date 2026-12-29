// The terminal the hub runs in: its size, its keys as herdr-app tells them ({ keystroke, key_char, modifiers }), its mouse,
// and what is typed or pasted. Everything it was told to do is undone when it ends.

// The alternate screen, without wrapping; the mouse with its moves (1003) in cells (1006); pastes marked (2004); its size in points
// told now and whenever it changes (2048).
const MODES = [1049, 1003, 1006, 2004, 2048];
const START = `${MODES.map((mode) => `\x1b[?${mode}h`).join("")}\x1b[?7l\x1b[2J`;
const END = `\x1b[?7h\x1b[?25h\x1b]111\x1b\\${MODES.toReversed().map((mode) => `\x1b[?${mode}l`).join("")}`;

const NAMED = { "\r": "enter", "\n": "enter", "\t": "tab", "\x7f": "backspace", "\b": "backspace", "\x1b": "escape", " ": "space" };
const AFTER_ESCAPE = { A: "up", B: "down", C: "right", D: "left", H: "home", F: "end", "1~": "home", "3~": "delete", "4~": "end", "5~": "pageup", "6~": "pagedown" };
const MOVED = 32, WHEEL_UP = 64, WHEEL_DOWN = 65;

const PASTE = /^\x1b\[200~([\s\S]*?)\x1b\[201~/;
const MOUSE = /^\x1b\[<(\d+);(\d+);(\d+)([Mm])/;
const SIZE = /^\x1b\[48;(\d+);(\d+);(\d+);(\d+)t/;
const NAMED_KEY = /^\x1b(?:\[|O)(?:1;\d+)?([A-HF]|\d~)/;
const OTHER = /^\x1b\[[\d;?]*[ -/]*[@-~]/;
// The rest of these is on its way.
const UNFINISHED = /^\x1b(\[[\d;<?]*|\[200~[\s\S]*)$/;

// on: { key(event), paste(text), press(x, y), move(x, y), wheel(x, y, by), size({ columns, rows, cell }) }. background: the pane's, null for its own.
export function start(on, background) {
  let waiting = "";
  process.stdin.setRawMode(true);
  process.stdin.setEncoding("utf8");
  process.stdin.on("data", (text) => { waiting = take(waiting + text, on); });
  process.stdin.on("end", () => process.exit(0));
  process.stdout.on("resize", () => on.size({ columns: process.stdout.columns, rows: process.stdout.rows, cell: null }));
  process.on("exit", () => process.stdout.write(END));
  process.stdout.write(`${START}${background ? `\x1b]11;${background}\x1b\\` : ""}`);
}

export const print = (text) => process.stdout.write(text);

// Tells of all that is there; answers what is not whole yet.
function take(input, on) {
  while (input) {
    if (input !== "\x1b" && UNFINISHED.test(input)) return input;
    input = input.slice(takeOne(input, on));
  }
  return "";
}

// Answers how long it was.
function takeOne(input, on) {
  const [, , paste, mouse, size, named, other] = [null, null, PASTE, MOUSE, SIZE, NAMED_KEY, OTHER].map((pattern) => pattern?.exec(input));
  if (paste) on.paste(paste[1].replace(/\s*[\r\n]\s*/g, " "));
  else if (mouse) tellMouse(Number(mouse[1]), Number(mouse[2]) - 1, Number(mouse[3]) - 1, mouse[4] === "m", on);
  else if (size) on.size(sizeIn(size.slice(1).map(Number)));
  else if (named) on.key(key(AFTER_ESCAPE[named[1]]));
  if (paste || mouse || size || named || other) return (paste ?? mouse ?? size ?? named ?? other)[0].length;
  const [character] = input;
  on.key(typed(character));
  return character.length;
}

function tellMouse(button, x, y, isLetGo, on) {
  if (button === WHEEL_UP || button === WHEEL_DOWN) on.wheel(x, y, button === WHEEL_UP ? -1 : 1);
  else if (button & MOVED) on.move(x, y);
  else if (button === 0 && !isLetGo) on.press(x, y);
}

function sizeIn([rows, columns, height, width]) {
  return { columns, rows, cell: width && height ? { width: width / columns, height: height / rows } : null };
}

function typed(character) {
  if (character === " ") return key("space", " ");
  if (NAMED[character]) return key(NAMED[character]);
  if (character < " ") return key(`ctrl-${String.fromCharCode(character.charCodeAt(0) + (character < "\x1b" ? 96 : 64))}`, null, true);
  return key(character, character);
}

function key(keystroke, key_char = null, control = false) {
  return { keystroke, key_char, modifiers: { control, platform: false, alt: false } };
}
