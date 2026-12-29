// herdr-app's Linear hub (mods/linear-hub) in a pane of Rex, opened by tree/linear.lua:
//   main.js hub ANSWER WORLD HERE       over the terminal of block HERE; what Rex is to do afterwards goes to the file ANSWER
//   main.js context ANSWER WORLD HERE   the issue of the branch the terminal beside it is on; it answers nothing
// WORLD: the file in which the tree keeps what is open.
import "./modules.js";
const host = await import("herdr");
const { Input } = await import("gpui-kit");
const { Hub } = await import("mods/linear-hub/hub.js");
const { ContextPane } = await import("mods/linear-hub/pane.js");
const { keyName } = await import("mods/linear-hub/keys.js");
const { drawHub, drawContext, SPINNER_MS } = await import("./draw.js");
const { Screen } = await import("./screen.js");
const { Pictures } = await import("./pictures.js");
const terminal = await import("./terminal.js");

const ASKS_AGAIN_WITHIN_MS = 500;
const LOOKS_AT_REX_EVERY_MS = 1000;
// Until the terminal has told its own.
const USUAL_CELL = { width: 8, height: 20 };

const [kind, answer, world, here] = process.argv.slice(2);
host.open(kind, world, here, answer);
const t = host.theme();
const pictures = new Pictures();
const size = { columns: process.stdout.columns, rows: process.stdout.rows, cell: USUAL_CELL };
const startedAt = Date.now();
let screen = null, pointer = null, isDue = false;

// What the hub's files act on herdr-app with.
const cx = Input.cx = {
  notify: redrawSoon,
  stop_propagation() {},
  spawn: (work) => { work(cx); },
  timer: { after: (ms, work) => setTimeout(() => work(cx), ms), every: (ms, work) => setInterval(() => work(cx), ms) },
  focus_handle: () => ({ focus: leaveTheLine }),
  open_url: (url) => { host.exec("open", [url]); },
  write_to_clipboard: (text) => host.copy(text),
};
const SCREENS = {
  hub: { view: Hub, draw: drawHub, background: t.popover, key: keyInHub },
  context: { view: ContextPane, draw: drawContext, background: null, key: (event) => cx.hub.keyDown(event, cx) },
};
const { view: View, draw, background, key } = SCREENS[kind];

terminal.start({ key, paste, press, move, wheel, size: resized }, background);
cx.hub = new View();
cx.hub.init(cx);
redrawSoon();
setInterval(() => { if (host.readWorld()) redrawSoon(); }, LOOKS_AT_REX_EVERY_MS);
setInterval(() => { if (cx.hub.work || cx.hub.model?.isLoading()) redrawSoon(); }, SPINNER_MS);

// The hub asks for the keyboard once more when it is up, as herdr-app takes it back while it opens. Rex doesn't, and by then
// somebody may be typing.
function leaveTheLine() {
  if (Date.now() - startedAt > ASKS_AGAIN_WITHIN_MS) cx.hub.prompt?.input.blur();
}

// Many things change in one breath; they are drawn once.
function redrawSoon() {
  if (isDue) return;
  isDue = true;
  setTimeout(redraw, 0);
}

function redraw() {
  isDue = false;
  const next = new Screen({ ...size, pointer, background });
  draw(next, t, cx.hub, cx);
  terminal.print(next.print(screen, pictures));
  screen = next;
}

// A key the bottom line is typed with goes there, unless the hub has a use for it even then. While w works, every key waits.
function keyInHub(event) {
  const { hub } = cx;
  if (hub.work) return;
  if (event.keystroke === "escape") leave(hub);
  else if (hub.prompt.name && event.keystroke === "enter") hub.prompt.enter(cx);
  else if (!hub.press(keyName(event), cx) && hub.prompt.name) hub.prompt.input.key(event);
  redrawSoon();
}

function leave(hub) {
  hub.escape();
  hub.changed(cx);
}

function paste(text) {
  if (cx.hub.prompt?.name) cx.hub.prompt.input.type(text);
}

function press(x, y) {
  screen?.clickAt({ x, y })?.();
  redrawSoon();
}

function move(x, y) {
  pointer = { x, y };
  redrawSoon();
}

function wheel(x, y, by) {
  screen?.wheelAt({ x, y })?.(by);
  redrawSoon();
}

// Rex moves what was printed, so all of it is printed anew.
function resized({ columns, rows, cell }) {
  if (columns === size.columns && rows === size.rows && (!cell || cell.width === size.cell.width && cell.height === size.cell.height)) return;
  Object.assign(size, { columns, rows, cell: cell ?? size.cell });
  terminal.print(`${pictures.forget()}\x1b[2J`);
  screen = null;
  redrawSoon();
}
