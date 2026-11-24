// What each action of keys.js does, and what a `linear-hub.<command>` does. `digit` is the
// digit pressed for a tab or a menu item.

import { drillSource } from "./sources.js";
import { browse, openPullRequest, yank, comment, work, workEach, workTogether, delegate, tellAgent, merge } from "./operations.js";
import { statusMenu, repeatMove, undoMove } from "./moves.js";

export const ACTIONS = {
  down: (hub) => hub.move(1),
  up: (hub) => hub.move(-1),
  halfDown: (hub) => hub.movePages(0.5),
  halfUp: (hub) => hub.movePages(-0.5),
  pageDown: (hub) => hub.movePages(1),
  pageUp: (hub) => hub.movePages(-1),
  top: (hub) => hub.goTo(0),
  bottom: (hub) => hub.goTo(Infinity),
  // h and l step tabs; inside something opened from a tab they go back out and further in.
  left: (hub) => (hub.model.drilled.length ? hub.back() : hub.model.stepTab(-1)),
  right: (hub, cx) => (hub.model.drilled.length ? enter(hub, cx) : hub.model.stepTab(1)),
  tab: (hub, cx, digit) => hub.model.selectTab(digit - 1),
  nextTab: (hub) => hub.model.stepTab(1),
  prevTab: (hub) => hub.model.stepTab(-1),
  nextView: (hub) => hub.model.stepView(1),
  prevView: (hub) => hub.model.stepView(-1),
  // The preview scrolled from the list, half a page at a time; Enter on an issue reads it.
  previewDown: (hub) => hub.scrollDocument(0.5),
  previewUp: (hub) => hub.scrollDocument(-0.5),
  togglePreview: (hub) => hub.model.togglePreview(),
  pick: (hub, cx, digit) => hub.choose(digit - 1, cx),
  enter,
  choose: (hub, cx) => hub.choose(hub.menu.at, cx),
  back: (hub) => hub.back(),
  browse,
  pullRequest: openPullRequest,
  yankKey: (hub, cx) => yank(hub, (issue) => issue.identifier, cx),
  yankUrl: (hub, cx) => yank(hub, (issue) => issue.url, cx),
  yankBranch: (hub, cx) => yank(hub, (issue) => issue.branchName, cx),
  status: statusMenu,
  repeatMove,
  undoMove,
  work,
  workEach,
  workTogether,
  comment,
  delegate,
  tellAgent,
  merge,
  refresh: (hub, cx) => hub.refresh(cx),
  search: (hub, cx) => hub.prompt.ask("search", hub.searchText(), cx),
  command: (hub, cx) => hub.prompt.ask("command", "", cx),
  nextMatch: (hub) => stepMatch(hub, 1),
  prevMatch: (hub) => stepMatch(hub, -1),
  fold: (hub) => hub.model.fold(),
  unfold: (hub) => hub.model.unfold(),
  toggleFold: (hub) => hub.model.toggleFold(),
  foldAll: (hub) => hub.model.foldAll(),
  unfoldAll: (hub) => hub.model.unfoldAll(),
  select: (hub) => hub.model.select(),
  help: (hub) => hub.openHelp(),
};

// From keys.json or `herdr-app do`. Esc arrives as `escape`; `press:<key>` presses any key the
// tables know, `type:<text>` fills the bottom line and `submit` enters it, so a binding or a
// script can drive the hub.
export const COMMANDS = {
  escape: (hub) => hub.escape(),
  press: (hub, cx, key) => hub.press(key, cx),
  // The input only reports what a person types, so a scripted text is reported by hand.
  type: (hub, cx, text) => {
    hub.prompt.input.set_value(text);
    hub.prompt.type(text, cx);
  },
  submit: (hub, cx) => hub.prompt.enter(cx),
};

// What Enter does on a row, by its kind.
const ENTER = {
  issue: (hub) => hub.read(),
  // Every pull request listed is one Linear follows, so it has Linear's review of it to open.
  pullRequest: (hub, row, cx) => hub.openUrl(row.pullRequest.reviewUrl, cx),
  project: (hub, row) => hub.model.drill(drillSource(row)),
  issueView: (hub, row) => hub.model.drill(drillSource(row)),
  projectView: (hub, row) => hub.model.drill(drillSource(row)),
  link: (hub, row, cx) => hub.openUrl(row.url, cx),
  fold: (hub) => hub.model.unfold(),
};

function enter(hub, cx) {
  if (hub.model.needsSignIn()) return hub.connect(cx);
  const row = hub.model.chosen();
  if (row) ENTER[row.kind](hub, row, cx);
}

function stepMatch(hub, delta) {
  if (hub.model.filter) hub.model.moveWrapped(delta);
  else hub.fail("No filter to step through; / sets one.");
}
