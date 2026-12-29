// The keys after ctrl+\ in a popup, as herdr-app shows them (mods/keys), opened by tree/prefix.lua:
//   main.js keys ANSWER GROUPS   the next key goes to the file ANSWER, for the tree to do; esc or a key without a use only closes it
// GROUPS: [{ name, keys: [{ key = as it is typed, says }] }] as JSON.
import { writeFileSync } from "node:fs";
import { theme } from "../linear/host.js";
import { Input } from "../linear/gpui.js";
import { Screen } from "../linear/screen.js";
import { Pictures } from "../linear/pictures.js";
import * as terminal from "../linear/terminal.js";
import { drawKeys, matchingKeys } from "./draw.js";

// Until the terminal has told its own.
const USUAL_CELL = { width: 8, height: 20 };

const [, answer, told] = process.argv.slice(2);
const groups = JSON.parse(told);
const known = new Set(groups.flatMap((group) => group.keys.map(({ key }) => key)));
const t = theme();
const pictures = new Pictures();
const size = { columns: process.stdout.columns, rows: process.stdout.rows, cell: USUAL_CELL };
const nothing = () => {};
let search = null; // the line typed in after "/"

terminal.start({ key, paste, press: nothing, move: nothing, wheel: nothing, size: resized }, t.popover);
redraw();

function key(event) {
  if (event.keystroke === "escape") leave();
  else if (search) keyInSearch(event);
  else if (event.key_char === "/") search = new Input();
  else leave([event.keystroke, event.key_char].find((name) => known.has(name)));
  redraw();
}

// Enter does the first key left, once something is typed.
function keyInSearch(event) {
  if (event.keystroke !== "enter") search.key(event);
  else if (search.value()) leave(matchingKeys(groups, search.value())[0]);
}

function paste(text) {
  search?.type(text);
  redraw();
}

// The tree isn't told where the command rex is; a pane is.
function leave(chosen) {
  if (chosen) writeFileSync(answer, JSON.stringify({ key: chosen, rex: `${process.env.REX_BIN_DIR}/rex` }));
  process.exit(0);
}

function resized({ columns, rows, cell }) {
  Object.assign(size, { columns, rows, cell: cell ?? size.cell });
  redraw();
}

// Seldom enough to print all of it each time.
function redraw() {
  const screen = new Screen({ ...size, pointer: null, background: t.popover });
  drawKeys(screen, t, groups, search);
  terminal.print(`${pictures.forget()}${screen.print(null, pictures)}`);
}
