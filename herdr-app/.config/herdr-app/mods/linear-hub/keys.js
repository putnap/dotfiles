// The hub's vim keys: one table per mode from key to action, read in one place (readKey).
// main.js decides what an action does; HELP is the same keys as the `?` screen lists them.

const MOVES = {
  j: "down", down: "down",
  k: "up", up: "up",
  "ctrl-d": "halfDown", "ctrl-u": "halfUp",
  "ctrl-f": "pageDown", pagedown: "pageDown",
  "ctrl-b": "pageUp", pageup: "pageUp",
  gg: "top", G: "bottom",
};
const ON_ISSUE = {
  o: "browse", gx: "browse",
  gp: "pullRequest",
  y: "yankKey", Y: "yankUrl", b: "yankBranch",
  c: "status", ".": "repeatMove", u: "undoMove",
  w: "work", a: "tellAgent", d: "delegate", m: "comment",
};
const BACK = { q: "back", backspace: "back", "-": "back" };
const HUB = { r: "refresh", "?": "help", ":": "command" };

const KEYS = {
  list: {
    ...MOVES, ...ON_ISSUE, ...BACK, ...HUB,
    h: "left", left: "left",
    l: "right", right: "right",
    gt: "nextTab", gT: "prevTab",
    H: "prevView", L: "nextView",
    J: "previewDown", K: "previewUp", p: "togglePreview",
    enter: "enter",
    M: "merge",
    "/": "search", n: "nextMatch", N: "prevMatch",
    zc: "fold", zo: "unfold", za: "toggleFold", zM: "foldAll", zR: "unfoldAll",
    V: "select",
  },
  // An issue is being read: the moves scroll it.
  reading: {
    ...MOVES, ...ON_ISSUE, ...BACK, ...HUB,
    h: "back", left: "back",
  },
  // A run of rows is chosen: what acts on all of them.
  visual: {
    ...MOVES,
    c: "status", ".": "repeatMove", y: "yankKey",
    a: "tellAgent", d: "delegate",
    w: "workEach", W: "workTogether",
    V: "back", q: "back",
  },
  menu: {
    j: "down", down: "down",
    k: "up", up: "up",
    enter: "choose",
    ...BACK, h: "back", left: "back",
  },
  // The prompt has the keyboard: only keys it doesn't type reach the list.
  prompt: {
    down: "down", "ctrl-n": "down",
    up: "up", "ctrl-p": "up",
  },
  // The context pane has the keyboard: the moves scroll its document.
  pane: {
    ...MOVES,
    o: "browse", gx: "browse", gp: "pullRequest",
    r: "refresh", q: "close",
  },
  // The help is up: / filters it, and what goes back closes it.
  help: { "/": "search", "?": "back", ...BACK },
};
// Modes where g and z open a two-key command.
const PREFIXED = new Set(["list", "reading", "visual", "pane"]);
const PREFIXES = new Set(["g", "z"]);
// What a digit does, by mode: in the list it goes to that tab, in a menu it picks that item.
const DIGITS = { list: "tab", menu: "pick" };

export const NO_KEYS = { prefix: "" };

export const HELP = [
  ["Move", [["j / k", "down / up"], ["gg / G", "first / last"], ["ctrl-d / ctrl-u", "half a page"], ["ctrl-f / ctrl-b", "a page"]]],
  ["Read", [["J / K", "scroll the preview half a page, from the list"], ["Enter", "read an issue: the moves then scroll it"], ["h, q, Esc", "back to the list"], ["p", "show or hide the preview"]]],
  ["Go", [["1-5", "that tab (3: On-call)"], ["h / l", "previous / next tab"], ["gt / gT", "next / previous tab"], ["H / L", "previous / next view (Issues, Reviews, Projects)"], ["Enter", "read an issue; open a project's or view's issues, a pull request's review in Linear"], ["h, q, -, Backspace", "back"]]],
  ["Find", [["/", "filter (Enter keeps it, Esc clears; nothing here: asks the whole workspace)"], ["n / N", "next / previous match"], [":ENG-123, :123", "open that issue"], [":signout, :q", "sign out of Linear, close"]]],
  ["Fold and select", [["zc / zo / za", "fold / unfold / toggle the group"], ["zM / zR", "fold / unfold every group"], ["V", "select rows; then c or . moves them all, y copies their keys, w gives each its own worktree and agent, W puts them all in one worktree with one agent, a asks your agent about them all, d delegates them"]]],
  ["On an issue", [["o, gx", "open in the browser"], ["gp", "its pull request, here: Enter is then its review in Linear, o is GitHub"], ["y / Y / b", "copy its key / URL / branch"], ["c", "change status (shown at once)"], [". / u", "move to that status again / undo the last move"], ["m", "write a comment"], ["w", "work on it: its worktree with an agent, or the agent already at it; not started and yours or nobody's, it becomes In Progress and yours"], ["a", "ask my agent: tell the agent you opened the hub from about it (a pull request too)"], ["d", "delegate it to the Hub agent, which works on the server"]]],
  ["On a pull request", [["Enter", "its review in Linear"], ["o", "the pull request on GitHub"], ["w", "work on it: its branch in a worktree with an agent, told to fix the review when there is something to fix; or the agent already at it"], ["a", "ask my agent about it"], ["M", "squash and merge, then offer to remove its worktree"]]],
  ["Hub", [["ctrl-shift-l", "outside the hub: the branch's issue and pull request as a pane"], ["r", "refresh"], ["?", "this help (/ filters it)"], ["Esc", "leave the prompt, clear the filter, go back, close"]]],
];

// The keys worth knowing where you are, for the bottom line, the most used first (a narrow
// window cuts the rest): by the prompt that is open, else the mode, else in the list the
// chosen row's kind. A hint is [key, what it does]; one that only applies sometimes names
// third what must then be true (hub.js's situation()).
const ALL_KEYS = ["?", "all keys"];
const PREVIEW = ["J / K", "scroll the preview", "previewShown"];
const FILTER = [["/", "filter"], ["n / N", "next / previous match", "filtered"], ["Esc", "clear the filter", "filtered"]];
const OUT = ["h", "back", "drilled"];
const ON_ISSUE_HINTS = [
  ["w", "work on it", "canWork"], ["w", "go to its agent", "hasAgent"],
  ["c", "status"], ["m", "comment"],
  ["gp", "pull request", "hasPullRequest"],
  ["a", "ask my agent", "fromAgent"], ["d", "delegate", "canDelegate"],
  ["y", "copy key"], ["o", "browser"],
];
const HINTS = {
  issue: [["Enter", "read"], ...ON_ISSUE_HINTS, PREVIEW, ...FILTER, OUT, ALL_KEYS],
  pullRequest: [
    ["Enter", "Linear's review"], ["o", "GitHub"],
    ["w", "work on it", "canWork"], ["w", "go to its agent", "hasAgent"], ["M", "merge", "canMerge"],
    ["a", "ask my agent", "fromAgent"], PREVIEW, ...FILTER, OUT, ALL_KEYS,
  ],
  project: [["Enter", "its issues"], ["o", "browser"], PREVIEW, ...FILTER, OUT, ALL_KEYS],
  issueView: [["Enter", "its issues"], ["o", "browser"], ...FILTER, ALL_KEYS],
  projectView: [["Enter", "its projects"], ["o", "browser"], ...FILTER, ALL_KEYS],
  link: [["Enter", "open"], ...FILTER, ALL_KEYS],
  fold: [["Enter", "unfold"], ["zR", "unfold all"], ["zM", "fold all"], ...FILTER, ALL_KEYS],
  empty: [OUT, ["h / l", "tabs"], ["H / L", "views"], ["r", "refresh"], ["q", "close"], ALL_KEYS],
  signIn: [["Enter", "sign in"], ["h / l", "tabs"], ["q", "close"], ALL_KEYS],
  reading: [["j / k", "scroll"], ["ctrl-d / ctrl-u", "half a page"], ["gg / G", "top / bottom"], ...ON_ISSUE_HINTS, ["h", "back"], ALL_KEYS],
  visual: [["j / k", "extend"], ["c", "status"], [".", "move again", "hasMoved"], ["y", "copy keys"], ["w", "worktree each"], ["W", "one worktree"], ["a", "ask my agent", "fromAgent"], ["d", "delegate"], ["V", "done"]],
  menu: [["j / k", "move"], ["1-9", "pick"], ["Enter", "choose"], ["Esc", "cancel"]],
  help: [["/", "filter"], ["?", "close"]],
  working: [],
  search: [["Enter", "keep"], ["Esc", "clear"], ["ctrl-n / ctrl-p", "move"]],
  command: [["Enter", "run"], ["Esc", "cancel"]],
  comment: [["Enter", "post"], ["Esc", "cancel"]],
  tell: [["Enter", "send"], ["Esc", "cancel"]],
};

// The hints of `where` that apply as things stand: [[key, what it does]].
export function hintsFor(where, situation) {
  const applies = ([, , when]) => !when || situation[when] === true;
  return HINTS[where].filter(applies).map(([key, does]) => [key, does]);
}

// The help's sections with only the keys `text` is found in, by key or by what it does.
export function filterHelp(sections, text) {
  const needle = text.trim().toLowerCase();
  const found = sections.map(([title, keys]) => [title, keys.filter(([key, does]) => `${key} ${does}`.toLowerCase().includes(needle))]);
  return found.filter(([, keys]) => keys.length > 0);
}

// The key as the tables name it: what a plain or shifted key types ("G", "/", whatever layout
// produced it), else the chord's spelling ("ctrl-d", "enter").
export function keyName(event) {
  const chord = event.modifiers.control || event.modifiers.platform || event.modifiers.alt;
  if (!chord && /^[!-~]$/.test(event.key_char ?? "")) return event.key_char;
  return shiftedLetter(event.keystroke) ?? event.keystroke;
}

// What `key` means in `mode`, given what was typed before it (`waiting`: a g or z waiting for
// its second key). Answers { waiting, action, digit }: `action` is null while a command is
// still being typed, `digit` the digit pressed for a tab or a menu item, else null.
export function readKey(mode, key, waiting) {
  if (DIGITS[mode] && /^[1-9]$/.test(key)) return { waiting: NO_KEYS, action: DIGITS[mode], digit: Number(key) };
  if (PREFIXED.has(mode) && !waiting.prefix && PREFIXES.has(key)) return { waiting: { prefix: key }, action: null, digit: null };
  return { waiting: NO_KEYS, action: KEYS[mode][waiting.prefix + key] ?? null, digit: null };
}

// A shifted letter arrives as "shift-g" when the event carries no typed character.
function shiftedLetter(keystroke) {
  const letter = /^shift-([a-z])$/.exec(keystroke)?.[1];
  return letter ? letter.toUpperCase() : null;
}
