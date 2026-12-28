// The sidebar's rows, drawn and walked in one order, as the Claude app's projects: each project's
// chats, then the Claudes in none, grouped by state (projects.js). Repositories are no rows: a chat
// says its machine, repository and branch itself. Below, the inbox: pinned agents, then blocked
// and done ones, newest first. Checkouts are still worked out, for the shell key and each chat's
// pull request, changes and ports; and folders (a worktree space in its repository's) for spaces' colours.
import { spaces, panes, agents, focused, terminals } from "herdr";
import { projectRows } from "./projects.js";
import { savedReady } from "./ready.js";

// firstPrompts: { address: prompt } for the agents with no title of their own (prompts.js).
// closedProjects: the folded sections (a project's id, or NO_PROJECT); toggledStates: the state
// headings folded, or unfolded, against their default (projects.js).
// { rows, checkouts, running, inbox, paths, tops, folderOf }: running is every running Claude's status
// and pull request's state, for ready.js; paths and tops are what git and gh are asked about;
// folderOf says which space's folder each space is drawn in (a worktree space, its repository's).
export function buildTree(git, firstPrompts, projects, closedProjects, toggledStates) {
  const here = focused();
  const allSpaces = spaces();
  const spaceOfTab = Object.fromEntries(allSpaces.flatMap((s) => s.tabs.map((t) => [t.id, s])));
  const allPanes = panes().filter((p) => p.terminal && spaceOfTab[p.tab]);
  const allAgents = agentsByGivenName(allSpaces, firstPrompts);
  const agentOfPane = Object.fromEntries(allAgents.map((a) => [a.pane, a]));
  const trees = spaceTrees(allSpaces, allPanes, spaceOfTab, git);
  const nameOf = Object.fromEntries(trees.map((tree) => [tree.space.id, tree.space.name]));
  const context = { here, agentOfPane, spaceOfTab, git, nameOf };
  const folders = projectFolders(trees);
  const checkouts = folders.flatMap((f) => folderPlaces(f.owner, f.worktrees)).map((place) => checkoutRow(place, agentsIn(place, context), context));
  const paneOf = Object.fromEntries(allPanes.map((p) => [p.pane, p]));
  const placeOf = (agent) => agentPlace(agent, paneOf[agent.pane], spaceOfTab, git, checkouts);
  const strays = sessionsWithoutTab(git);
  const shells = shellSpaces(allSpaces, allPanes, spaceOfTab, agentOfPane, here);
  const rows = projectRows(projects, closedProjects, { agents: allAgents, strays, shells, here, placeOf, ready: savedReady(), toggledStates });
  return {
    rows,
    checkouts,
    running: Object.fromEntries([
      ...allAgents.map((agent) => [agent.address, { status: agent.status, pullRequest: placeOf(agent).pullRequest?.state ?? null }]),
      ...strays.map((stray) => [stray.address, { status: stray.status, pullRequest: null }]),
    ]),
    folderOf: Object.fromEntries(folders.flatMap((f) => [f.owner, ...f.worktrees].map((tree) => [tree.space.id, f.owner.space]))),
    inbox: [...inboxRows(allAgents, here, nameOf), ...strayInboxRows(strays)],
    paths: [...allPanes.map((p) => ({ machine: spaceOfTab[p.tab].machine, folder: p.cwd })), ...allSpaces.map((s) => ({ machine: s.machine, folder: s.folder })), ...helperFolders()].filter((f) => f.folder),
    tops: [
      ...checkouts.filter((c) => c.top).map((c) => ({ machine: c.machine, top: c.top })),
      ...[...allAgents.map(placeOf), ...strays].flatMap((place) => place.tops.map((top) => ({ machine: place.machine, top }))),
    ],
  };
}

// Each space as the checkout it is (its home), its panes there, and its panes in other checkouts.
function spaceTrees(allSpaces, allPanes, spaceOfTab, git) {
  const checkoutOf = (p) => git.checkout(spaceOfTab[p.tab].machine, p.cwd);
  return allSpaces.map((shown) => {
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
}

// Every space with no agent in it, a shell's row in the sidebar: one opened with cmd+shift+n, or
// one left after its agent ended. A Claude still starting isn't an agent to Herdr yet, but no shell
// either. A click goes to the space.
function shellSpaces(allSpaces, allPanes, spaceOfTab, agentOfPane, here) {
  const starting = new Set(terminals().filter((t) => t.state === "live" && t.argv?.includes("claude")).map((t) => t.address));
  const panesIn = (space) => allPanes.filter((p) => spaceOfTab[p.tab].id === space.id);
  const quiet = allSpaces.filter((space) => panesIn(space).length > 0 && !panesIn(space).some((p) => agentOfPane[p.pane] || starting.has(p.terminal)));
  return quiet.map((space) => ({
    kind: "shell", key: `shell:${space.id}`, stop: false, machine: space.machine ?? null, name: space.name, folder: (space.folder ?? "").split("/").pop(),
    here: panesIn(space).some((p) => p.pane === here?.pane), target: { space: space.id },
  }));
}

// Where an agent works: its machine, its checkout's branch, pull request and changes, and every
// checkout its servers may run in (workTops).
function agentPlace(agent, pane, spaceOfTab, git, checkouts) {
  const space = pane ? spaceOfTab[pane.tab] : null;
  const machine = space?.machine ?? null;
  const checkout = checkouts.find((c) => c.agents.some((a) => a.address === agent.address));
  return {
    machine, folder: pane?.cwd ?? "",
    top: checkout?.top ?? null, branch: checkout?.branch ?? null, repo: checkout?.repo ?? null,
    pullRequest: checkout?.pullRequest ?? null, changes: checkout?.changes ?? null,
    tops: workTops(agent.address, machine, [pane?.cwd, space?.folder], git),
    changedAt: space?.tabs.find((t) => t.id === pane.tab)?.changed_at ?? 0,
  };
}

// Every checkout a Claude's servers may run in: its own folders' and those of every terminal it
// started, and they in turn (servers, scripts, its sub-agents'), so its ports follow it wherever it is listed.
function workTops(address, machine, folders, git) {
  const started = startedBy(address, terminals().filter((t) => t.state === "live"));
  const tops = [...folders, ...started.map((t) => t.cwd)].map((folder) => folder && git.checkout(machine, folder)?.top);
  return [...new Set(tops.filter(Boolean))];
}

function startedBy(address, live) {
  return live.filter((t) => t.parent === address).flatMap((t) => [t, ...startedBy(t.address, live)]);
}

// Where the terminals no tab shows (servers, scripts, sessions) work, so git is asked about them too.
function helperFolders() {
  return terminals().filter((t) => t.state === "live" && t.cwd && !t.labels?.["herdr.tab"]).map((t) => {
    const [, machine = null] = t.address.split("/").reverse();
    return { machine, folder: t.cwd };
  });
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

// A lit row the walk can't stop on is passed: the walk starts from the lit row it can stop on, or
// the first press would only land on the row the focus is already on.
function focusedIndex(list) {
  const stop = list.findIndex((r) => r.here && r.stop);
  return stop !== -1 ? stop : list.findIndex((r) => r.here);
}

// Where the shell key goes from the focused checkout: from an agent to its first shell, from a
// shell to the next, and from the last back to the agent it left (`leftAgent`, an address).
// { newTab } when the checkout has no shell yet; null outside every checkout (buildTree's checkouts).
export function shellStop(checkouts, leftAgent) {
  const row = checkouts.find((c) => c.here || c.agents.some((agent) => agent.focused));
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

// Every live agent session no tab shows gets a row, even one another agent started with `hc run`;
// a helper shell or server has none. A click gives it a space (Herdr labels the terminals it shows).
function sessionsWithoutTab(git) {
  const strays = terminals().filter((t) => t.state === "live" && t.status && !t.labels?.["herdr.tab"]);
  return strays.map((t) => {
    const [terminal, machine = null] = t.address.split("/").reverse();
    return {
      kind: "session", key: `session:${t.address}`, stop: false, machine, terminal,
      address: t.address, parent: t.parent ?? null,
      name: t.name || t.title || t.address,
      status: t.status === "error" ? "blocked" : t.status,
      folder: (t.cwd ?? "").split("/").pop(),
      tops: workTops(t.address, machine, [t.cwd], git),
    };
  });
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

// The agents working in a checkout.
function agentsIn(place, context) {
  return place.panes.map((p) => context.agentOfPane[p.pane]).filter(Boolean);
}

// A checkout: its branch, pull request and changes, its shells (one a tab) and its agents.
function checkoutRow(place, agentsHere, context) {
  const shells = shellsOf(place, context);
  return {
    ...checkoutFacts(place.checkout, place.space.id, context.git), spaceId: place.space.id, shells,
    agents: agentsHere.map((agent) => ({ address: agent.address, focused: agent.pane === context.here?.pane })),
    here: shells.some((shell) => shell.focused),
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

// What a checkout's chats say, and where its repository is (repoTop): the branch, its pull request
// (with the Linear issue it links) and its uncommitted changes.
function checkoutFacts(checkout, spaceId, git) {
  const machine = machineOfSpace(spaceId);
  return {
    machine,
    top: checkout?.top ?? null,
    branch: checkout?.branch ?? null,
    repo: checkout ? repoName(checkout.repo) : null,
    repoTop: checkout ? checkout.repo.replace(/\/\.git$/, "") : null,
    changes: checkout?.changes ?? null,
    pullRequest: checkout ? git.pullRequest(machine, checkout.top) : null,
  };
}

// git's common dir ("/p/js/.git") names its repository, from a worktree too.
function repoName(gitDir) {
  return gitDir.replace(/\/\.git$/, "").split("/").pop();
}

// The machine a space lives on; null for this computer.
function machineOfSpace(spaceId) {
  return spaces().find((s) => s.id === spaceId)?.machine ?? null;
}

// An agent goes by the name a person gave its pane or tab; else by its terminal's title, and one
// that titles nothing itself (Claude Code on the devbox) by what it was first asked.
function agentsByGivenName(allSpaces, firstPrompts) {
  const tabNames = Object.fromEntries(allSpaces.flatMap((s) => s.tabs.filter((t) => t.named).map((t) => [t.id, t.name])));
  return agents().map((agent) => ({ ...agent, title: agent.pane_name || tabNames[agent.tab] || firstPrompts[agent.address] || agent.title }));
}

// A session started without a tab waits on you unseen otherwise: it joins the inbox after the
// agents, and a click gives it a space as its sidebar row does.
function strayInboxRows(strays) {
  const waiting = strays.filter((stray) => stray.status === "blocked" || stray.status === "done");
  return waiting.map((stray) => ({
    kind: "inbox", key: `inbox:${stray.address}`, stop: true, machine: stray.machine, spaceName: "no tab yet", here: false,
    agent: { address: stray.address, status: stray.status, title: stray.name, pinned: false, seq: 0, tab_name: null },
    target: { giveSpace: stray },
  }));
}

function inboxRows(allAgents, here, nameOf) {
  const waiting = allAgents.filter((a) => a.pinned || a.status === "blocked" || a.status === "done");
  waiting.sort((a, b) => (b.pinned - a.pinned) || (b.seq - a.seq));
  return waiting.map((agent) => ({ kind: "inbox", key: `inbox:${agent.address}`, stop: true, agent, spaceName: nameOf[agent.space] ?? agent.space_name, machine: machineOfSpace(agent.space), here: agent.pane === here?.pane, target: { terminal: agent.address } }));
}
