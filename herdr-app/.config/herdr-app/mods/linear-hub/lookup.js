// What Enter does with a search or a command typed on the bottom line.

import { findSource } from "./sources.js";

// The `:` commands that aren't something to look for.
const EX = {
  signout: (hub, cx) => hub.disconnect(cx),
  q: (hub) => hub.close(),
  help: (hub) => hub.openHelp(),
};

// A filter nothing here matches is taken to the whole workspace.
export function confirmSearch(hub, text, cx) {
  if (!text || hub.model.shown().length > 0) return;
  hub.model.setFilter("");
  findInWorkspace(hub, text, cx);
}

// :signout and the like, else an issue's key or number, or words to look for.
export function runCommand(hub, text, cx) {
  if (!text) return;
  const command = EX[text];
  if (command) command(hub, cx);
  else findInWorkspace(hub, text, cx);
}

// What Linear has for `text`, listed, with the first found chosen and previewed.
function findInWorkspace(hub, text, cx) {
  hub.say(`Looking for "${text}" in Linear…`);
  hub.task(cx, async () => {
    const source = findSource(text);
    const rows = await source.load();
    if (rows.length === 0) return hub.fail(source.empty);
    hub.say("");
    hub.model.drillInto(source, rows);
  });
}
