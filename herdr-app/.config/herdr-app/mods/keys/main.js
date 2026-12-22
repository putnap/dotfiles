// The keys herdr's old TUI had where herdr-app has no command for them. The layout
// docks a hidden copy that takes "keys.<command>" from keys.json; "keys.prefix" opens a second copy
// as a popup that takes the key after ctrl+\, as herdr's prefix does, and lists what each one does.
// The popup hands the key back to the docked copy to act on: it closes as the key is pressed, and
// with it anything it had started (a lazygit popup waiting on its terminal) would stop.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { run, hc, exec, appHome, readTextFile, keys, panes, spaces, machines, focused, agents, props, openOverlay, closeOverlay, nextCommand, notify, theme, shared, setShared } from "herdr";

const DEFAULT_AGENT = ["claude"];
const NAV_KEYS = { left: "ctrl-h", down: "ctrl-j", up: "ctrl-k", right: "ctrl-l" };
const NVIM_WINCMD_KEYS = { left: "h", down: "j", up: "k", right: "l" };
const NVIM_RESIZE_KEYS = { left: "<C-S-Left>", down: "<C-S-Down>", up: "<C-S-Up>", right: "<C-S-Right>" };

// What keys.json sends this mod, by command.
const COMMANDS = {
  prefix: () => openOverlay({ mod: "keys", kind: "dialog", width: 980, height: 440, props: { prefix: true } }),
  "nav-left": () => navigate("left"),
  "nav-down": () => navigate("down"),
  "nav-up": () => navigate("up"),
  "nav-right": () => navigate("right"),
  "resize-left": () => resize("left"),
  "resize-down": () => resize("down"),
  "resize-up": () => resize("up"),
  "resize-right": () => resize("right"),
  "break-pane": () => breakPane(),
  "hunk-open": () => openHunk(),
  "new-space": () => newSpace(),
  lazygit: () => toolPopup(["lazygit"]),
  "worktree-pick": () => worktreePicker(),
  "worktree-remove": () => worktree("remove", REMOVE_W, REMOVE_H),
  pressed: () => PREFIX[shared("keys.pressed")]?.[1]?.(),
  press: (key) => PREFIX[key]?.[1]?.(),
  help: () => keyHelp(),
};

// The keys after the prefix, in the groups the popup shows: key → [what it does, action]; "/" is
// the popup's own, so it has no action. Chords
// are keystrokes ("ctrl-g"); shifted keys are the character they type ("X", "$"), so they hold
// on any keyboard layout. Keys sharing a label show as one row.
const PREFIX_GROUPS = {
  Tabs: {
    c: ["new", () => run("tab.new")],
    C: ["new with the agent", () => run("tab.new", { argv: DEFAULT_AGENT })],
    n: ["next", () => run("tab.next")],
    p: ["previous", () => run("tab.prev")],
    ",": ["rename", () => run("tab.rename")],
    T: ["rename", () => run("tab.rename")],
    "&": ["close", () => run("tab.close")],
    X: ["close", () => run("tab.close")],
    ...tabNumberKeys(),
  },
  Spaces: {
    s: ["go to…", () => run("mod.open", { name: "picker" })],
    w: ["go to…", () => run("mod.open", { name: "picker" })],
    "ctrl-o": ["go to…", () => run("mod.open", { name: "picker" })],
    N: ["new", () => newSpace()],
    "$": ["rename", () => run("space.rename")],
    W: ["rename", () => run("space.rename")],
    D: ["close", () => closeSpace()],
    "ctrl-g": ["new or open worktree", () => worktreePicker()],
    "ctrl-x": ["remove worktree", () => worktree("remove", REMOVE_W, REMOVE_H)],
  },
  Panes: {
    v: ["split right", () => run("pane.split", { direction: "right" })],
    "|": ["split right", () => run("pane.split", { direction: "right" })],
    "-": ["split down", () => run("pane.split", { direction: "down" })],
    j: ["go down", () => run("pane.go", { direction: "down" })],
    k: ["go up", () => run("pane.go", { direction: "up" })],
    l: ["go right", () => run("pane.go", { direction: "right" })],
    o: ["next", () => cyclePane()],
    tab: ["next", () => cyclePane()],
    ";": ["last", () => lastPane()],
    K: ["swap up", () => run("pane.swap", { direction: "up" })],
    J: ["swap down", () => run("pane.swap", { direction: "down" })],
    "{": ["swap left", () => run("pane.swap", { direction: "left" })],
    "}": ["swap right", () => run("pane.swap", { direction: "right" })],
    z: ["zoom", () => run("pane.zoom")],
    x: ["close", () => closePane()],
  },
  Agent: {
    m: ["pin", () => pinAgent()],
    f: ["fork into a pane", () => forkAgent("right")],
    F: ["fork into a tab", () => forkAgent("tab")],
    "<": ["rename the session", () => renameSession()],
    t: ["its terminal, and back", () => run("tree.shell")],
  },
  Review: {
    r: ["hunk on/off", () => toggleHunk()],
    R: ["answer hunk notes", () => askToAnswerNotes()],
  },
  "Git & links": {
    g: ["lazygit", () => toolPopup(["lazygit"])],
    h: ["GitHub dashboard", () => toolPopup(["gh-dash"])],
    i: ["pull request", () => openPullRequest()],
    I: ["Linear issue", () => openIssue()],
    a: ["artifacts", () => artifactPicker()],
  },
  App: {
    "ctrl-s": ["settings", () => run("app.settings")],
    "/": ["search these keys", null],
    "?": ["all keys", () => keyHelp()],
  },
};
// The popup's columns, top to bottom, by group.
const PREFIX_COLUMNS = [["Tabs", "Spaces"], ["Panes"], ["Agent", "Review"], ["Git & links", "App"]];
const PREFIX = Object.assign({}, ...Object.values(PREFIX_GROUPS));

function tabNumberKeys() {
  const keys = {};
  for (let n = 1; n <= 9; n++) keys[String(n)] = ["go to tab n", () => run("tab.select", { index: n })];
  return keys;
}

export default class Keys extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.search = null;
    this.lit = props()?.lit ?? 0; // the machine menu's lit row
    if (isPrefixPopup() || isMachineMenu()) cx.timer.after(0, () => this.handle.focus());
    else cx.spawn(async (cx) => receiveCommands(cx));
  }

  render() {
    if (isPrefixPopup()) return prefixPopup(this);
    if (isMachineMenu()) return machineMenu(this);
    rememberFocus();
    return div();
  }

  // "/" in the popup: a search line replaces the title and the columns narrow as it's typed;
  // enter runs the first key left, once something is typed.
  startSearch(cx) {
    this.search = InputState.new({ placeholder: "search the keys after ctrl+\\" });
    this.search.on("change", (_event, cx) => cx.notify());
    this.search.on("submit", () => this.runFirstMatch());
    cx.timer.after(0, () => this.search.focus());
    cx.notify();
  }

  runFirstMatch() {
    if (!this.query()) return;
    const key = matchingKeys(this.query())[0];
    closeOverlay(props().overlay);
    if (key) actOnPrefixKey(key);
  }

  query() {
    return this.search?.value().toLowerCase() ?? "";
  }
}

async function receiveCommands(cx) {
  for (;;) {
    const command = await nextCommand();
    await runCommand(command);
    cx.notify();
  }
}

// One failing command must not end the loop: every later key would go unanswered.
async function runCommand(command) {
  const { name, value } = commandParts(command);
  try {
    await COMMANDS[name]?.(value);
  } catch (error) {
    notify({ title: `keys: ${command} failed`, body: String(error?.message ?? error), level: "error" });
  }
}

// "press:z" is the command press with the value z, as keys.json's "name:value".
function commandParts(command) {
  const at = command.indexOf(":");
  if (at < 0) return { name: command, value: null };
  return { name: command.slice(0, at), value: command.slice(at + 1) };
}

// which-key's look: every group at once, in columns, the keys in the accent colour.
function prefixPopup(view) {
  const t = theme();
  const query = view.query();
  return v_flex().id("prefix").track_focus(view.handle).size_full().p(14).gap(10).bg(t.popover).text_size(12)
    .on_key_down((event, cx) => onPrefixPopupKey(view, event, cx))
    .child(view.search ? searchLine(view.search, t) : div().text_color(t.foreground).font_semibold().child("ctrl+\\  then…"))
    .child(h_flex().items_start().gap(24).children(PREFIX_COLUMNS.map((groups) => prefixColumn(groups, query, t))));
}

// Searching, the typed keys are the search's; only esc is the popup's. Stopping a key here would
// keep its text from the search line.
function onPrefixPopupKey(view, event, cx) {
  if (view.search) {
    if (event.key === "escape") closeOverlay(props().overlay);
    return;
  }
  cx.stop_propagation();
  if (isModifierOnly(event.key)) return;
  const key = prefixKey(event);
  if (key === "/") return view.startSearch(cx);
  closeOverlay(props().overlay);
  if (key) actOnPrefixKey(key);
}

function searchLine(search, t) {
  return Input.new(search).h(28).flex_none().px(8).rounded(7).border_1().border_color(t.accent).bg(t.background).text_color(t.foreground);
}

function prefixColumn(groups, query, t) {
  const shown = groups.map((name) => prefixGroup(name, query, t)).filter(Boolean);
  return v_flex().flex_1().min_w(0).gap(10).children(shown);
}

// null when the search leaves none of the group's rows.
function prefixGroup(name, query, t) {
  const rows = prefixRows(PREFIX_GROUPS[name]).filter((row) => rowMatches(row, query));
  if (rows.length === 0) return null;
  return v_flex().gap(2).child(div().h(18).text_size(11).font_medium().text_color(t.dim).child(name))
    .children(rows.map((row) => h_flex().h(20).items_center().gap(10)
      .child(div().w(72).flex_none().truncate().text_color(t.accent).font_semibold().child(row.shown))
      .child(div().flex_1().min_w(0).truncate().text_color(t.muted).child(row.label))));
}

// { label, keys, shown } per row: keys sharing a label join, and a long run shows as its ends ("1…9").
function prefixRows(group) {
  const keysByLabel = new Map();
  for (const [key, [label]] of Object.entries(group)) keysByLabel.set(label, [...(keysByLabel.get(label) ?? []), key]);
  return [...keysByLabel].map(([label, keys]) => ({ label, keys, shown: keys.length > 3 ? `${keys[0]}…${keys.at(-1)}` : keys.join(" ") }));
}

function rowMatches(row, query) {
  return !query || row.label.toLowerCase().includes(query) || row.keys.some((key) => key.toLowerCase().includes(query));
}

// The first key of every row the search leaves, in the order the popup shows them.
function matchingKeys(query) {
  return PREFIX_COLUMNS.flat().flatMap((name) => prefixRows(PREFIX_GROUPS[name])).filter((row) => rowMatches(row, query)).map((row) => row.keys[0]);
}

function prefixKey(event) {
  return [event.keystroke, event.key_char, event.key].find((key) => PREFIX[key]);
}

function actOnPrefixKey(key) {
  setShared("keys.pressed", key);
  run("keys.pressed");
}

function isModifierOnly(key) {
  return ["shift", "control", "alt", "platform", "function", "capslock"].includes(key);
}

// ctrl+hjkl as smart-splits: Neovim gets the key and moves between its own splits, calling back
// at an edge (nvim/lua/plugins/smart-splits.lua); elsewhere the pane moves, and with nowhere to go
// the program gets the key, so ctrl+l still clears and ctrl+h still deletes.
async function navigate(direction) {
  const here = focused();
  if (!here?.terminal) return run("pane.go", { direction });
  if (focusedProgram(here) === "nvim") return pressNvimKey(here.terminal, direction);
  await goPane(direction);
  if (focused()?.pane === here.pane) pressKey(here.terminal, NAV_KEYS[direction]);
}

// run() only queues the command; focused() shows the move after the app's next turn.
async function goPane(direction) {
  run("pane.go", { direction });
  await exec("true", []);
}

// On another machine Neovim's at_edge callback reaches that machine's app, not this window, so the
// edge is checked from here, over the socket Neovim listens on (nvim/lua/plugins/smart-splits.lua).
async function pressNvimKey(terminal, direction) {
  if (focusedMachine() && await nvimAtEdge(terminal, direction)) return goPane(direction);
  pressKey(terminal, NAV_KEYS[direction]);
}

// ctrl+shift+arrows as smart-splits resize (tmux.conf): a Neovim with splits resizes its own
// windows (nvim/lua/config/keymaps.lua); otherwise the pane's border moves.
async function resize(direction) {
  const here = focused();
  if (here?.terminal && focusedProgram(here) === "nvim" && await nvimHasSplits(here.terminal)) {
    return sendToNvim(here.terminal, NVIM_RESIZE_KEYS[direction]);
  }
  run("pane.resize", { direction });
}

async function nvimHasSplits(terminal) {
  const windows = await askNvim(terminal, ["--remote-expr", 'winnr("$")']);
  return windows.code === 0 && Number(windows.stdout) > 1;
}

async function nvimAtEdge(terminal, direction) {
  const atEdge = await askNvim(terminal, ["--remote-expr", `winnr("${NVIM_WINCMD_KEYS[direction]}") == winnr()`]);
  return atEdge.code === 0 && atEdge.stdout.trim() === "1";
}

function sendToNvim(terminal, keys) {
  return askNvim(terminal, ["--remote-send", keys]);
}

// The socket is on the machine Neovim runs on, named by its terminal there ("papulab/t4g" is t4g).
function askNvim(terminal, args) {
  const id = terminal.split("/").pop();
  return exec("sh", ["-c", 'id=$1; shift; exec nvim --server "$HOME/.local/state/nvim/hc/$id.sock" "$@"', "sh", id, ...args], { on: focusedMachine() });
}

function focusedProgram(here) {
  return panes().find((p) => p.pane === here.pane)?.program?.key;
}

// Typed as the person's own key: hc keys waits until they stop typing (herdr-core #52).
function pressKey(terminal, keys) {
  run("terminal.send_key", { keys, terminal });
}

// herdr's last_pane. The docked copy re-renders on every focus change and notes the pane left.
const focusTrail = { current: null, previous: null };

function rememberFocus() {
  const pane = focused()?.pane;
  if (pane && pane !== focusTrail.current) {
    focusTrail.previous = focusTrail.current;
    focusTrail.current = pane;
  }
}

function lastPane() {
  if (panes().some((p) => p.pane === focusTrail.previous)) run("pane.focus", { pane: focusTrail.previous });
}

function cyclePane() {
  const here = focused();
  const tabPanes = panes().filter((p) => p.tab === here?.tab);
  const at = tabPanes.findIndex((p) => p.pane === here?.pane);
  if (tabPanes.length > 1) run("pane.focus", { pane: tabPanes[(at + 1) % tabPanes.length].pane });
}

// cmd+n: a new space. With another machine in reach it asks where first, the machine you are
// on already lit, so enter alone is what it was; with none there is nothing to ask.
function newSpace() {
  const names = machineNames();
  if (names.length < 2) return run("space.new");
  const lit = Math.max(0, names.indexOf(focusedMachine()));
  openOverlay({ mod: "keys", kind: "dialog", width: 300, height: MACHINE_MENU_PADDING + MACHINE_ROW_HEIGHT * (names.length + 1), props: { machines: names, lit } });
}

// This computer (null), then every other machine that can be reached.
function machineNames() {
  return [null, ...machines().filter((machine) => machine.name && machine.layout !== "unavailable").map((machine) => machine.name)];
}

// The machine the focused space is on; null for this computer.
function focusedMachine() {
  return spaces().find((space) => space.id === focused()?.space)?.machine ?? null;
}

const MACHINE_ROW_HEIGHT = 30;
const MACHINE_MENU_PADDING = 20;
// What a key does to the lit row.
const MACHINE_MENU_STEPS = { j: 1, down: 1, "ctrl-n": 1, k: -1, up: -1, "ctrl-p": -1 };

// The machines as rows under one heading: a digit takes its row, enter the lit one.
function machineMenu(view) {
  const t = theme();
  const names = props().machines;
  return v_flex().id("machines").track_focus(view.handle).size_full().p(MACHINE_MENU_PADDING / 2).bg(t.popover).text_size(13)
    .on_key_down((event, cx) => onMachineMenuKey(view, names, event, cx))
    .child(h_flex().h(MACHINE_ROW_HEIGHT).px(8).items_center().text_size(11).font_medium().text_color(t.dim).child("New space on"))
    .children(names.map((name, i) => h_flex().id(`machine-${i}`).h(MACHINE_ROW_HEIGHT).px(8).gap(10).items_center().rounded(6).cursor_pointer()
      .when(i === view.lit, (row) => row.bg(t.selected))
      .hover((row) => row.bg(t.hover))
      .on_click(() => newSpaceOn(name))
      .child(div().w(10).flex_none().text_color(t.accent).font_semibold().child(String(i + 1)))
      .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(name ?? "this computer"))));
}

function onMachineMenuKey(view, names, event, cx) {
  cx.stop_propagation();
  const step = MACHINE_MENU_STEPS[event.keystroke];
  const digitRow = names[Number(event.key) - 1];
  if (step) view.lit = (view.lit + step + names.length) % names.length;
  else if (event.key === "enter") newSpaceOn(names[view.lit]);
  else if (digitRow !== undefined) newSpaceOn(digitRow);
  else if (event.key === "escape") closeOverlay(props().overlay);
  cx.notify();
}

function newSpaceOn(name) {
  run("space.new", { machine: name ?? "" });
  closeOverlay(props().overlay);
}

// herdr's break-pane: the terminal leaves its split and comes back as a tab of its own.
function breakPane() {
  const terminal = focused()?.terminal;
  if (!terminal) return;
  run("terminal.park", { terminal });
  run("terminal.keep", { terminal, place: "tab" });
}

// A tool the focused terminal would run itself (lazygit, gh-dash): on its machine, in its folder.
function toolPopup(argv) {
  const machine = focusedMachine();
  if (!machine) return openPopup(folderArgs(focused()?.cwd), argv);
  return openPopup(["--on", machine, ...folderArgs(focused()?.cwd)], throughItsShell(argv));
}

// herdr-core starts a program with its own PATH, which on another machine lacks the tools a shell
// finds there (mise's on Linux: lazygit, the atuin a Claude hook calls) and what .zshrc sets.
function throughItsShell(argv) {
  return ["zsh", "-lic", 'exec "$@"', "zsh", ...argv];
}

// One of herdr-app's own scripts, which live on this computer: it runs here.
function popup(argv, width, height) {
  return openPopup(folderArgs(folderHere()), argv, width, height);
}

// herdr's popup commands: a terminal over the window that closes when its program exits. A dialog
// takes the keyboard itself; pane.focus can't reach a terminal in one ("no such pane").
async function openPopup(where, argv, width = 0.9, height = 0.9) {
  const started = await hc(["run", "--bg", "--json", ...where, "--", ...argv]);
  if (started.code !== 0) return notify({ title: `${argv[0]} didn't start`, body: started.stderr, level: "error" });
  const { address } = JSON.parse(started.stdout);
  openOverlay({ kind: "dialog", width, height, layout: popupLayout(address) });
  return address;
}

// The popup mod ends the terminal when the popup is dismissed, by a click beside it say.
function popupLayout(terminal) {
  return { type: "column", children: [
    { type: "block", size: { px: 0 }, content: { mod: "popup", props: { terminal } } },
    { type: "block", content: { terminal } },
  ] };
}

// The focused terminal's folder when it is on this computer: a popup runs here, where another
// machine's folder is not there to start in.
function folderHere() {
  return focusedMachine() ? undefined : focused()?.cwd ?? undefined;
}

function folderArgs(cwd) {
  return cwd ? ["--cwd", cwd] : [];
}

// The fzf pickers at herdr's 70% × 60% of the window, kept within sizes that read well on a
// laptop and on an ultrawide.
const PICKER = { width: { share: 0.7, min: 1200, max: 1500 }, height: { share: 0.6, min: 700, max: 900 } };

async function worktreePicker() {
  const size = await windowSize();
  const argv = ["bash", `${appHome()}/mods/git-worktree/pick.sh`, focusedMachine() ?? "", focused()?.cwd ?? ""];
  popup(argv, fit(size.width, PICKER.width), fit(size.height, PICKER.height));
}

// The agents' pages, to open one in the browser.
async function artifactPicker() {
  const size = await windowSize();
  popup(["bash", `${appHome()}/mods/keys/artifacts.sh`], fit(size.width, PICKER.width), fit(size.height, PICKER.height));
}

// A share of the window's side in px, between min and max, and never past the window. Unknown
// side: the plain share.
function fit(side, { share, min, max }) {
  if (!side) return share;
  return Math.min(side * 0.95, Math.max(min, Math.min(max, side * share)));
}

// ctrl+?: every key in one fzf list. The popup's terminal is watched without blocking the command
// loop, so other keys still answer while the list is open.
const KEY_HELP_CHOICE = "/tmp/herdr-app-keys-help.choice";
const PREFIX_SHOWN = "prefix";

async function keyHelp() {
  const size = await windowSize();
  const argv = ["bash", `${appHome()}/mods/keys/help.sh`, keyHelpRows(), KEY_HELP_CHOICE];
  const terminal = await popup(argv, fit(size.width, PICKER.width), fit(size.height, PICKER.height));
  if (terminal) runChosenKeyOnExit(terminal);
}

// The prefix's keys first, by group, then keys.json's, by section: "action<TAB>keys  what  where".
function keyHelpRows() {
  const prefixed = Object.entries(PREFIX_GROUPS).flatMap(([group, entries]) =>
    Object.entries(entries).map(([key, [what]]) => keyHelpRow(`keys.press:${key}`, `${PREFIX_SHOWN} ${readableKeys(key)}`, what, group)));
  const bound = keys().map((k) => keyHelpRow(k.action, readableKeys(k.keys), actionLabel(k.action), k.section));
  return [...prefixed, ...bound].join("\n");
}

function keyHelpRow(action, shownKeys, what, where) {
  return `${action}\t${shownKeys.padEnd(24)} ${what.padEnd(36)} ${where}`;
}

// keys.json's ctrl-shift-j reads as ctrl+shift+j; a last "-" is the minus key itself.
function readableKeys(chord) {
  return chord.replace(/-(?=.)/g, "+");
}

function actionLabel(action) {
  if (action.startsWith("send:")) return `type ${JSON.stringify(action.slice(5))}`;
  const { name, value } = commandParts(action);
  return [name.replace(/[._-]/g, " "), value].filter(Boolean).join(" ");
}

async function runChosenKeyOnExit(terminal) {
  try {
    await waitForExit(terminal);
    const action = (await readTextFile(KEY_HELP_CHOICE))?.trim();
    if (action) await runAction(action);
  } catch (error) {
    notify({ title: "keys: the chosen key failed", body: String(error?.message ?? error), level: "error" });
  }
}

// hc wait checks in every few minutes while the terminal still runs.
async function waitForExit(terminal) {
  for (;;) {
    const waited = await hc(["wait", terminal, "--json"]);
    if (waited.code !== 0 || JSON.parse(waited.stdout).reason !== "timeout") return;
  }
}

// herdr-app do takes keys.json's actions as written: "tab.select:1", "keys.press:z".
async function runAction(action) {
  const done = await exec("herdr-app", ["do", action]);
  if (done.code !== 0) notify({ title: `${action} can't run from here`, body: done.stdout || done.stderr, level: "error" });
}

// herdr-app has no window-size API; it saves the window's bounds [x, y, width, height] in
// window.json as the window moves. 0 × 0 when it can't be read.
async function windowSize() {
  const text = await readTextFile(`${appHome()}/window.json`).catch(() => null);
  const bounds = text ? JSON.parse(text).bounds : null;
  return bounds ? { width: bounds[2], height: bounds[3] } : { width: 0, height: 0 };
}

// Closing a space's last pane closes the space, so it goes the way closeSpace does.
function closePane() {
  if (closesItsSpace(focused())) return closeSpace();
  run("pane.close");
}

// A worktree's space asks to remove the worktree and its branch (git-worktree's dialog, which
// says what would be lost); any other space closes without asking.
async function closeSpace() {
  if (await isLinkedWorktree(focused()?.cwd, focusedMachine())) return worktree("remove", REMOVE_W, REMOVE_H);
  run("space.close", { id: focused()?.space, confirmed: true });
}

function closesItsSpace(here) {
  const tabs = new Set((spaces().find((space) => space.id === here?.space)?.tabs ?? []).map((tab) => tab.id));
  return panes().filter((pane) => tabs.has(pane.tab)).length === 1;
}

// A linked worktree keeps its git dir apart from the main checkout's (.git/worktrees/<name>).
async function isLinkedWorktree(folder, machine) {
  if (!folder) return false;
  const r = await gitDirs(folder, machine);
  if (r.code !== 0) return false;
  const [gitDir, commonDir] = r.stdout.trim().split("\n");
  return gitDir !== commonDir;
}

// herdr.exec throws when the folder is gone (a worktree removed outside herdr); that space just
// closes, so a missing folder reads as no repo.
async function gitDirs(folder, machine) {
  try {
    return await exec("git", ["rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir"], { cwd: folder, on: machine });
  } catch {
    return { code: 1, stdout: "", stderr: "" };
  }
}

// git-worktree's removal dialog: a row for each thing removing the worktree touches.
const REMOVE_W = 760;
const REMOVE_H = 320;

// git-worktree is Herdr's worktree mod cloned to put checkouts where herdr's own flow does.
function worktree(action, width, height) {
  const here = focused();
  openOverlay({ mod: "git-worktree", kind: "dialog", width, height, props: { space: here?.space, folder: here?.cwd, action } });
}

// Agent fork: the focused Claude session
// resumed as a copy, in its permission mode, beside it or in a tab.
async function forkAgent(place) {
  const session = await focusedClaudeSession();
  if (!session) return notify({ title: "No Claude session to fork", body: "The focused pane runs no Claude", level: "error" });
  const argv = ["claude", "--resume", session.sessionId, "--fork-session", ...(await permissionMode(session.sessionId))];
  run("terminal.open", { argv: focusedMachine() ? throughItsShell(argv) : argv, folder: session.cwd, place });
}

async function renameSession() {
  const session = await focusedClaudeSession();
  if (!session) return notify({ title: "No Claude session to rename", body: "The focused pane runs no Claude", level: "error" });
  openOverlay({ mod: "rename-session", kind: "dialog", width: 420, height: 210, props: { terminal: focused().terminal, name: session.name ?? "" } });
}

// Claude keeps each running process's session (id, cwd, name) in sessions/<pid>.json, on the
// machine the terminal runs on.
async function focusedClaudeSession() {
  const terminal = focused()?.terminal;
  if (!terminal) return null;
  const shown = await hc(["get", terminal, "--json"]);
  const pid = shown.code === 0 ? JSON.parse(shown.stdout).foreground?.pid : null;
  if (!pid) return null;
  const file = await exec("sh", ["-c", 'cat "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions/$1.json"', "sh", String(pid)], { on: focusedMachine() });
  return file.code === 0 ? JSON.parse(file.stdout) : null;
}

// The mode the session last ran in, from its transcript, which can be too long to read whole.
async function permissionMode(sessionId) {
  const found = await exec("sh", ["-c", 'grep -ho \'"permissionMode":"[A-Za-z]*"\' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$1".jsonl | tail -n 1', "sh", sessionId], { on: focusedMachine() });
  const mode = found.stdout.match(/"permissionMode":"([A-Za-z]+)"/)?.[1];
  return mode ? ["--permission-mode", mode] : [];
}

// hunk (a terminal diff viewer) reviews the focused checkout in a pane beside it: notes you write
// with c, and the agent's replies, show beside the code while its window stays open.
const HUNK_ARGV = ["hunk", "diff", "--watch", "--transparent-bg", "--agent-notes"];

async function toggleHunk() {
  const shown = hunkPane();
  if (shown) run("pane.close", { pane: shown.pane });
  else await openHunk();
}

async function openHunk() {
  const shown = hunkPane();
  if (shown) run("pane.focus", { pane: shown.pane });
  else run("pane.split", { direction: "right", argv: [...HUNK_ARGV, ...(await reviewBase(focusedCheckout()))] });
}

// hunk diffs the working tree against where the branch left origin's main, so committed and
// uncommitted work show together; on a clean main with nothing unpushed, the last commit.
const REVIEW_BASE = [
  'base=$(git merge-base origin/HEAD HEAD) || exit 0',
  'if [ "$base" = "$(git rev-parse HEAD)" ] && [ -z "$(git status --porcelain)" ]; then base=HEAD~1; fi',
  'echo "$base"',
].join("\n");

async function reviewBase(where) {
  const found = await exec("sh", ["-c", REVIEW_BASE], where);
  const base = found.stdout.trim();
  return base ? [base] : [];
}

function hunkPane() {
  const tab = focused()?.tab;
  return panes().find((p) => p.tab === tab && p.program?.name === "hunk") ?? null;
}

// The tab's agent gets how to answer, so it needs no hunk skill: list your notes, reply to each.
const ANSWER_NOTES = [
  "Answer my review notes in the live Hunk window for this repository.",
  "Read them with `hunk session comment list --repo . --type user --json`,",
  "then reply in each note's own thread with `hunk session comment apply --repo . --stdin --focus`, one item per note",
  "({\"replyTo\": <its noteId>, \"summary\": <your answer>, \"author\": \"Claude\"}).",
  "Keep each answer to one or two plain sentences: no rationale, no quoting the note;",
  "change code only where a note asks for it.",
].join(" ");

async function askToAnswerNotes() {
  const tab = focused()?.tab;
  const agent = agents().find((a) => a.tab === tab);
  if (!agent) return notify({ title: "No agent in this tab", body: "Start one to answer the hunk notes", level: "info" });
  await hc(["send", agent.address, ANSWER_NOTES]);
}

function focusedAgent() {
  const here = focused();
  return agents().find((a) => a.pane === here?.pane);
}

function pinAgent() {
  const agent = focusedAgent();
  if (agent) run("terminal.pin", { terminal: agent.address, pinned: !agent.pinned });
}

// Linear's links come from its bot's comment on the pull request (as herdr's sidebar/open.sh).
const LINEAR_ISSUE = /https:\/\/linear\.app\/[\w-]+\/issue\/[A-Za-z]+-\d+/;
const LINEAR_REVIEW = /https:\/\/linear\.app\/[\w-]+\/review\/[\w-]+/;
const LINEAR_WORKSPACE = /https:\/\/linear\.app\/([\w-]+)\//;

// herdr's prefix+i and prefix+shift+i (sidebar/open.sh): the pull request where it's reviewed,
// Linear's review when the repo is wired to Linear, else GitHub; and its Linear issue, which
// before there is a pull request the branch's ticket still names.
async function openPullRequest() {
  const where = focusedCheckout();
  const links = await pullRequestLinks(where);
  const url = links?.review ?? links?.github;
  if (url) await exec("open", [url]);
  else notify({ title: "No pull request", body: `for ${where.cwd}`, level: "info" });
}

async function openIssue() {
  const where = focusedCheckout();
  const url = (await pullRequestLinks(where))?.issue ?? (await issueFromTicket(where));
  if (url) await exec("open", [url]);
  else notify({ title: "No Linear issue", body: `for ${where.cwd}`, level: "info" });
}

// The focused terminal's folder, on the machine it is on: gh and git run there (a papulab
// space's folder isn't on this computer); the browser opens here.
function focusedCheckout() {
  return { cwd: focused()?.cwd, on: focusedMachine() };
}

async function pullRequestLinks(where) {
  const pr = await exec("gh", ["pr", "view", "--json", "url,body,comments"], where);
  if (pr.code !== 0) return null;
  const view = JSON.parse(pr.stdout);
  const text = pullRequestText(view);
  return { github: view.url, review: text.match(LINEAR_REVIEW)?.[0] ?? null, issue: text.match(LINEAR_ISSUE)?.[0] ?? null };
}

// The Linear workspace is read off the repo's recent pull requests, which its bot links.
async function issueFromTicket(where) {
  const branch = await exec("git", ["rev-parse", "--abbrev-ref", "HEAD"], where);
  const ticket = branch.stdout.match(/([A-Za-z]+-\d+)/)?.[1]?.toUpperCase();
  if (!ticket) return null;
  const recent = await exec("gh", ["pr", "list", "--state", "all", "--limit", "5", "--json", "body,comments"], where);
  const workspace = recent.code === 0 ? JSON.parse(recent.stdout).map(pullRequestText).join(" ").match(LINEAR_WORKSPACE)?.[1] : null;
  return workspace ? `https://linear.app/${workspace}/issue/${ticket}` : null;
}

function pullRequestText(pr) {
  return [pr.body ?? "", ...(pr.comments ?? []).map((c) => c.body ?? "")].join(" ");
}

function isPrefixPopup() {
  return Boolean(props()?.prefix);
}

function isMachineMenu() {
  return Boolean(props()?.machines);
}
