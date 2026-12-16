// The sidebar's rows, drawn and walked in one order, as t3code's project folders: each space a
// folder, a repository's worktree spaces inside its main checkout's. In a folder, one line per
// checkout, as Paseo's and Orca's workspaces, with its agents as rows under it. Tabs and shells
// are never rows; a checkout's line carries its shells instead. Below, the inbox: pinned agents, then blocked and done ones, newest first.
// Another machine's folders come last, under a row naming it; in the inbox, where machines mix,
// its agents say it themselves. A terminal no tab shows comes right under whoever started it, else last on its machine.
import { spaces, panes, agents, focused, machines, terminals } from "herdr";
import { ticketOf } from "./git.js";

// firstPrompts: { address: prompt } for the agents with no title of their own (prompts.js).
// { rows, inbox, paths, tops, folderOf }: paths and tops are what git and gh are asked about;
// folderOf says which space's folder each space is drawn in (a worktree space, its repository's).
export function buildTree(git, closedFolders, firstPrompts) {
  const here = focused();
  const allSpaces = spaces();
  const spaceOfTab = Object.fromEntries(allSpaces.flatMap((s) => s.tabs.map((t) => [t.id, s])));
  const allPanes = panes().filter((p) => p.terminal && spaceOfTab[p.tab]);
  const allAgents = agentsByGivenName(allSpaces, firstPrompts);
  const agentOfPane = Object.fromEntries(allAgents.map((a) => [a.pane, a]));
  const checkoutOf = (p) => git.checkout(spaceOfTab[p.tab].machine, p.cwd);

  const trees = allSpaces.map((shown) => {
    const own = allPanes.filter((p) => spaceOfTab[p.tab].id === shown.id);
    const checkout = homeCheckout(git.checkout(shown.machine, shown.folder), own.map(checkoutOf));
    const space = { ...shown, name: spaceName(shown, checkout) };
    const inHome = (p) => !checkoutOf(p) || checkoutOf(p).top === checkout?.top;
    const others = [...new Set(own.filter((p) => !inHome(p)).map((p) => checkoutOf(p).top))];
    return {
      space, checkout,
      home: own.filter(inHome),
      groups: others.map((top) => ({ top, checkout: checkoutOf(own.find((p) => checkoutOf(p)?.top === top)), panes: own.filter((p) => checkoutOf(p)?.top === top) })),
    };
  });

  const nameOf = Object.fromEntries(trees.map((tree) => [tree.space.id, tree.space.name]));
  const context = { here, agentOfPane, spaceOfTab, git, nameOf };
  const folders = projectFolders(trees);
  return {
    rows: machineSections(folders, sessionsWithoutTab()).flatMap((section) => sectionRows(section, closedFolders, context)),
    folderOf: Object.fromEntries(folders.flatMap((f) => [f.owner, ...f.worktrees].map((tree) => [tree.space.id, f.owner.space]))),
    inbox: inboxRows(allAgents, here, nameOf),
    paths: [...allPanes.map((p) => ({ machine: spaceOfTab[p.tab].machine, folder: p.cwd })), ...allSpaces.map((s) => ({ machine: s.machine, folder: s.folder }))].filter((f) => f.folder),
    tops: trees.flatMap((t) => [t.checkout, ...t.groups.map((g) => g.checkout)].filter(Boolean).map((c) => ({ machine: t.space.machine, top: c.top }))),
  };
}

// A space is its folder's checkout while any of its panes is still in it, so an agent moving into
// a worktree doesn't take the space along; else its first pane's (the folder has been left).
function homeCheckout(folderCheckout, paneCheckouts) {
  if (folderCheckout && paneCheckouts.some((c) => c?.top === folderCheckout.top)) return folderCheckout;
  return paneCheckouts[0] ?? folderCheckout;
}

// herdr-app calls an unnamed space after where its first terminal is, which an agent moving into
// a worktree changes; after its home checkout's folder instead, it stays put.
function spaceName(space, checkout) {
  return space.named || !checkout ? space.name : checkout.top.split("/").pop();
}

// Where shift+down (step 1) or shift+up (-1) lands in `list` (the tree's rows as drawn, or the
// inbox as it was on entering it): the next stop after where the walk last landed, or after the
// row the focus is on when it has moved since, round the ends. The tree walk leaves the inbox
// out: its agents are rows of the tree too, so walking on into it jumped back up the tree.
export function nextStop(list, cursor, step) {
  const found = cursor ? list.findIndex((r) => r.key === cursor.key) : focusedIndex(list);
  const from = found !== -1 ? found : step > 0 ? -1 : list.length;
  for (let i = 1; i <= list.length; i++) {
    const row = list[wrap(from + step * i, list.length)];
    if (row.stop) return row;
  }
  return null;
}

// A folder's header is lit along with its own tab's row below it: the walk starts from the row
// it can stop on, or the first press would only land on the row the focus is already on.
function focusedIndex(list) {
  const stop = list.findIndex((r) => r.here && r.stop);
  return stop !== -1 ? stop : list.findIndex((r) => r.here);
}

// Where the shell key goes from the focused checkout: from an agent to its first shell, from a
// shell to the next, and from the last back to the agent it left (`leftAgent`, an address).
// { newTab } when the checkout has no shell yet; null outside every checkout.
export function shellStop(rows, leftAgent) {
  const row = rows.find((r) => r.kind === "checkout" && (r.here || r.agents.some((agent) => agent.focused)));
  if (!row) return null;
  const next = row.shells[row.shells.findIndex((shell) => shell.focused) + 1];
  if (next) return { pane: next.pane };
  if (!row.here) return { newTab: { space: row.spaceId, folder: row.top ?? undefined } };
  const back = row.agents.find((agent) => agent.address === leftAgent) ?? row.agents[0];
  return back ? { terminal: back.address } : { pane: row.shells[0].pane };
}

// herdr's attention.jump: the agent that most recently came to need you, blocked or done.
export function latestAttention(tree) {
  const waiting = tree.inbox.filter((r) => r.agent.status === "blocked" || r.agent.status === "done");
  return waiting.reduce((latest, r) => (latest && latest.agent.seq > r.agent.seq ? latest : r), null);
}

function wrap(index, length) {
  return ((index % length) + length) % length;
}

// This computer's folders first, then each other machine's (`machine` is its name, null here):
// every machine herdr knows, so one with no space yet still has a row to open one from.
function machineSections(folders, sessions) {
  const machineOf = (folder) => folder.owner.space.machine ?? null;
  const known = [...machines().map((machine) => machine.name), ...folders.map(machineOf)];
  const others = [...new Set(known)].filter((machine) => machine !== null);
  return [null, ...others].map((machine) => ({
    machine,
    folders: folders.filter((folder) => machineOf(folder) === machine),
    sessions: sessions.filter((session) => session.machine === machine),
  }));
}

// Every live terminal no tab shows gets a row, so what an agent starts with `hc run` is where it
// told you it is; a click gives it a space (Herdr labels the terminals it shows).
function sessionsWithoutTab() {
  const strays = terminals().filter((t) => t.state === "live" && !t.labels?.["herdr.tab"]);
  return strays.map((t) => {
    const [terminal, machine = null] = t.address.split("/").reverse();
    return {
      kind: "session", key: `session:${t.address}`, stop: false, machine, terminal,
      address: t.address, parent: t.parent ?? null,
      name: t.name || t.title || t.address,
      status: SESSION_STATUS[t.status] ?? "idle",
      folder: (t.cwd ?? "").split("/").pop(),
    };
  });
}

// A shell or server has no agent status; it shows as an agent at rest.
const SESSION_STATUS = { working: "working", blocked: "blocked", error: "blocked", done: "done", idle: "idle" };

// A section's folders; another machine's come under one row naming it, so no row inside has to.
// A session comes right under the row of whoever started it, else last on its machine.
function sectionRows({ machine, folders, sessions }, closedFolders, context) {
  const drawn = folders.flatMap((folder) => folderRows(folder, closedFolders.has(folder.owner.space.id), context));
  const startedBy = (row) => sessions.filter((session) => session.parent && session.parent === addressOf(row));
  const withStarted = (row) => [row, ...startedBy(row).flatMap(withStarted)];
  const shown = new Set([...drawn, ...sessions].map(addressOf));
  const unplaced = sessions.filter((session) => !session.parent || !shown.has(session.parent));
  const rows = [...drawn.flatMap(withStarted), ...unplaced.flatMap(withStarted)];
  return machine ? [{ kind: "machine", key: `machine:${machine}`, name: machine, stop: false }, ...rows] : rows;
}

function addressOf(row) {
  if (row.kind === "agent") return row.agent.address;
  if (row.kind === "session") return row.address;
  return null;
}

// herdr nests a repository's linked worktrees in its main checkout's space, but only for a
// repository with both open; every other space is a folder of its own. One folder per repository:
// a second space on the main checkout (a shell cd'd back into it) nests in the first one's too.
// A repository is its path on its machine: the same path on another machine is another one.
function projectFolders(trees) {
  const ownerOf = repoOwners(trees);
  const folderOf = (t) => (t.checkout ? ownerOf.get(repoOf(t)) : null) ?? t;
  return trees.filter((t) => folderOf(t) === t).map((owner) => ({
    owner,
    worktrees: trees.filter((t) => t !== owner && folderOf(t) === owner),
  }));
}

// Each repository's first space on its main checkout.
function repoOwners(trees) {
  const owners = new Map();
  for (const t of trees) {
    if (t.checkout && !t.checkout.linked && !owners.has(repoOf(t))) owners.set(repoOf(t), t);
  }
  return owners;
}

function repoOf(tree) {
  return `${tree.space.machine ?? ""}:${tree.checkout.repo}`;
}

// A closed folder hides its rows, says how many agents it hides and the most urgent one's
// status, and is itself the stop; so is an open folder with nothing in it.
function folderRows({ owner, worktrees }, closed, context) {
  const inside = folderPlaces(owner, worktrees).flatMap((place) => placeRows(place, context));
  const hiddenAgents = closed ? inside.filter((r) => r.kind === "agent").map((r) => r.agent) : [];
  const header = {
    kind: "folder", key: `space:${owner.space.id}`, space: owner.space,
    drift: owner.checkout?.drift ?? null,
    stop: closed || inside.length === 0, closed,
    hiddenCount: hiddenAgents.length,
    dot: mostUrgent(hiddenAgents),
    here: owner.home.some((p) => p.pane === context.here?.pane && !p.status),
    focused: [owner, ...worktrees].some((t) => t.space.id === context.here?.space),
    target: { space: owner.space.id },
  };
  return [header, ...(closed ? [] : inside)];
}

// Every checkout the folder's spaces are in, each once: a worktree two spaces work in is one
// piece of work. The main checkout's comes first, then each worktree's.
function folderPlaces(owner, worktrees) {
  const onMain = worktrees.filter((tree) => !tree.checkout?.linked);
  const onWorktrees = worktrees.filter((tree) => tree.checkout?.linked);
  const found = [homePlace(owner), ...onMain.flatMap(spacePlaces), ...groupPlaces(owner), ...onWorktrees.flatMap(spacePlaces)];
  const keys = [...new Set(found.map((place) => place.key))];
  return keys.map((key) => {
    const parts = found.filter((place) => place.key === key);
    return { ...parts[0], panes: parts.flatMap((place) => place.panes) };
  });
}

function spacePlaces(tree) {
  return [homePlace(tree), ...groupPlaces(tree)];
}

function homePlace(tree) {
  return { key: placeKey(tree, tree.checkout), checkout: tree.checkout, space: tree.space, panes: tree.home };
}

function groupPlaces(tree) {
  return tree.groups.map((group) => ({ key: placeKey(tree, group.checkout), checkout: group.checkout, space: tree.space, panes: group.panes }));
}

// A space outside git is a place of its own.
function placeKey(tree, checkout) {
  return checkout ? `checkout:${tree.space.machine ?? ""}:${checkout.top}` : `checkout:space:${tree.space.id}`;
}

// A checkout is one line that says its branch, pull request and changes and leads to its shells,
// with its agents as rows under it. Tabs and shells are never rows. The walk stops on agents,
// and on a checkout only when it has none.
function placeRows(place, context) {
  const agentsHere = place.panes.map((p) => context.agentOfPane[p.pane]).filter(Boolean);
  return [checkoutRow(place, agentsHere, context), ...agentsHere.map((agent) => agentRow(agent, place, context))];
}

function agentRow(agent, place, { here, nameOf }) {
  return { kind: "agent", key: `agent:${agent.address}`, stop: true, agent, spaceName: nameOf[agent.space], branch: place.checkout?.branch ?? null, here: agent.pane === here?.pane, target: { terminal: agent.address } };
}

// The line lands on its first shell, else its first agent, else the space it was made as.
function checkoutRow(place, agentsHere, context) {
  const shells = shellsOf(place, context);
  const target = shells[0] ? { pane: shells[0].pane } : agentsHere[0] ? { terminal: agentsHere[0].address } : { space: place.space.id };
  return {
    kind: "checkout", key: place.key, stop: agentsHere.length === 0, name: place.space.name,
    ...checkoutFacts(place.checkout, place.space.id, context.git), spaceId: place.space.id, shells,
    agents: agentsHere.map((agent) => ({ address: agent.address, focused: agent.pane === context.here?.pane })),
    here: shells.some((shell) => shell.focused),
    target,
  };
}

// The checkout's terminals with no agent in them, one a tab, by the tab's name.
function shellsOf(place, { here, agentOfPane, spaceOfTab }) {
  const plain = place.panes.filter((p) => !agentOfPane[p.pane]);
  return [...new Set(plain.map((p) => p.tab))].map((tab) => {
    const inTab = plain.filter((p) => p.tab === tab);
    return { pane: inTab[0].pane, name: tabName(spaceOfTab[tab], tab), focused: inTab.some((p) => p.pane === here?.pane) };
  });
}

// A tab nobody named goes by its number, as the tab bar shows it.
function tabName(space, tab) {
  const at = space.tabs.findIndex((t) => t.id === tab);
  const name = space.tabs[at].name || String(at + 1);
  return /^\d+$/.test(name) ? `tab ${name}` : name;
}

// What a checkout's line says: the branch, whether it's a linked worktree, its pull request
// (with the Linear issue it links) and its uncommitted changes.
function checkoutFacts(checkout, spaceId, git) {
  const machine = machineOfSpace(spaceId);
  return {
    machine,
    top: checkout?.top ?? null,
    branch: checkout?.branch ?? null,
    worktree: Boolean(checkout?.linked),
    changes: checkout?.changes ?? null,
    pullRequest: checkout ? git.pullRequest(machine, checkout.top) : null,
  };
}

// The machine a space lives on; null for this computer.
function machineOfSpace(spaceId) {
  return spaces().find((s) => s.id === spaceId)?.machine ?? null;
}

const URGENCY = ["blocked", "working", "done"];

// An agent goes by the name a person gave its pane or tab; else by its terminal's title, and one
// that titles nothing itself (Claude Code on the devbox) by what it was first asked.
function agentsByGivenName(allSpaces, firstPrompts) {
  const tabNames = Object.fromEntries(allSpaces.flatMap((s) => s.tabs.filter((t) => t.named).map((t) => [t.id, t.name])));
  return agents().map((agent) => ({ ...agent, title: agent.pane_name || tabNames[agent.tab] || firstPrompts[agent.address] || agent.title }));
}

function mostUrgent(list) {
  return URGENCY.find((status) => list.some((a) => a.status === status)) ?? null;
}

function inboxRows(allAgents, here, nameOf) {
  const waiting = allAgents.filter((a) => a.pinned || a.status === "blocked" || a.status === "done");
  waiting.sort((a, b) => (b.pinned - a.pinned) || (b.seq - a.seq));
  return waiting.map((agent) => ({ kind: "inbox", key: `inbox:${agent.address}`, stop: true, agent, spaceName: nameOf[agent.space] ?? agent.space_name, machine: machineOfSpace(agent.space), here: agent.pane === here?.pane, target: { terminal: agent.address } }));
}
