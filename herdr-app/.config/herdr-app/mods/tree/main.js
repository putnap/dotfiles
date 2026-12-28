// herdr's sidebar (local-plugins/sidebar) in Herdr: the projects and their chats, grouped by state,
// with the inbox and clauth's accounts below them, drawn as t3code's sidebar. Collapsing narrows it
// to a strip of space tiles instead of hiding it, so shift+up/down still walk it (tree.next / tree.previous).
import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, spaces, focused, theme, nextCommand, setAgentOrder, keys, agents, openOverlay, notify, checking, window, props } from "herdr";
import { Git, ticketOf, openReview } from "./git.js";
import { buildTree, nextStop, latestAttention, shellStop } from "./model.js";
import { publishSpaceColors, machineColor, repoColor } from "./colors.js";
import { askAccounts, accountsShelf } from "./accounts.js";
import { askCacheExpiries } from "./cache.js";
import { askFirstPrompts } from "./prompts.js";
import { askPorts, portsKey, chatPortsKey } from "./ports.js";
import { askReviews, reviewEvents, hasReviews, reviewsShelf, noProjectShelf, openReviews } from "./reviews.js";
import { checkAtuinSync, announce, atuinSyncShelf } from "./atuin-sync.js";
import { checkGcloud, signIn, announce as announceGcloud, signInShelf, unsharedShelf, SIGNED_IN_EVERYWHERE } from "./gcloud.js";
import { pullArtifacts, openNewestPage } from "./artifacts.js";
import { savedProjects, saveProjects, rememberPullRequests, pullRequestsInNoProject, NO_PROJECT } from "./projects.js";
import { resumeChat, moveToProject, pickPlace, chatOfAgent, rememberRunningChats, forgetEmptyChats, keepJoinedChats, labelProjectChats, joinOpenersProject, focusStartedChat, giveSpace, askPlace, focusedPlace } from "./chats.js";
import { openProjectMenu, askProjectName, projectOverlay, askChatIn, askLooseChat } from "./project-menu.js";
import { requestsToOpen, announceRequests, requestShelf, reportsToPass, passReport, AskedTabDialog } from "./asked-tabs.js";
import { rememberPlaces } from "./places.js";
import { followReady, dismissReady } from "./ready.js";
import { ProjectPanel, PANEL_ID, panelFacts, panelChats, projectToShow, mainChatOf, pullRequestsSeen, publishPanel, panelWanted, togglePanel, age } from "./panel.js";
import { askLastSaid } from "./said.js";
import { askWorkedIn, askPullRequestsMade } from "./worked.js";

const EXPANDED_WIDTH = 280;
// The 20px icons with 11px either side.
const COLLAPSED_WIDTH = 42;
// Every row's text and icons start and end this far from the sidebar's edges, as its footer's.
const INSET = 16;
const ICONS = "mods/workspace-chrome";
// A row's title as large as the terminals' text (herdr's 14px), the line under it a step smaller.
const TITLE_SIZE = 14;
const META_SIZE = 12;

export default class Tree extends View {
  init(_props, cx) {
    // The tree layout docks this mod again on the right as the project panel (panel.js).
    if (props()?.panel) {
      this.overlay = new ProjectPanel();
      return;
    }
    // The sidebar opens this mod again as its projects' menus and dialogs (project-menu.js).
    if (props()?.projects) {
      this.overlay = projectOverlay(props().projects, cx);
      return;
    }
    // And as the question whether a chat may run something on another machine (asked-tabs.js).
    if (props()?.askedTab) {
      this.overlay = new AskedTabDialog(props().askedTab);
      return;
    }
    this.git = new Git();
    this.width = EXPANDED_WIDTH;
    this.cursor = null;
    this.leftAgent = null;
    this.inboxOpen = true;
    this.openProject = null; // the one project open, or none
    this.noProjectClosed = false;
    this.toggledStates = new Set(); // state headings folded, or unfolded, against their default (projects.js)
    this.focusTrail = []; // the panes focused lately, oldest first
    this.seenAgents = null; // the agents' addresses as of the last render; null before the first
    this.statusesBefore = null; // { address: status } as of the last render, for ready.js
    this.drag = null; // { row, from, moving, pointer, zones, over }: a chat pressed, then dragged
    this.cacheExpiries = {};
    this.firstPrompts = {};
    this.ports = {};
    this.lastSaid = {}; // { address: words } for the project panel's chats (said.js)
    this.workedIn = {}; // { address: [folder, …] } they last cd'd into (worked.js)
    this.pullRequestsMade = {}; // { session: [url, …] } the projects' chats made (worked.js)
    this.saidAsked = null; // which of them, in which state, were last asked about
    this.panelShown = null; // null before the first render
    this.accounts = [];
    this.accountsOpen = false;
    this.reviews = null; // not asked yet
    this.panelProject = null; // the project the panel tells about (panel.js projectToShow)
    this.noProjectPullRequestsOpen = false;
    this.tabRequests = []; // what chats ask to run on other machines (asked-tabs.js)
    this.reportsPassed = new Set(); // the ids of what those reported back
    this.atuinProblems = [];
    this.gcloud = SIGNED_IN_EVERYWHERE;
    this.gcloudSigningIn = false;
    cx.spawn(async (cx) => this.receiveCommands(cx));
    if (checking()) return; // a check loads the mod once; git, gh and lsof would run for real
    this.startRefreshing(cx);
  }

  startRefreshing(cx) {
    cx.timer.every(15000, (cx) => windowShown() && this.refreshGit(cx));
    this.refreshEachMinute(cx);
    cx.timer.every(60000, (cx) => windowShown() && this.refreshEachMinute(cx)); // also redraws the relative times
    this.refreshAccounts(cx);
    cx.timer.every(30000, (cx) => windowShown() && this.refreshAccounts(cx));
    this.refreshReviews(cx);
    cx.timer.every(180000, (cx) => windowShown() && this.refreshReviews(cx));
    // Also while hidden: a chat waits for them.
    cx.timer.every(1000, (cx) => this.followAskedTabs(cx));
    // Also while hidden: it puts a rebooted machine's atuin key back, and the shelf waits for you.
    this.refreshAtuinSync(cx);
    cx.timer.every(300000, (cx) => this.refreshAtuinSync(cx));
    // Also while hidden: a sign-in that ran out is a toast, and a new one goes on to every machine.
    this.refreshGcloud(cx);
    cx.timer.every(300000, (cx) => this.refreshGcloud(cx));
  }

  render(cx) {
    if (this.overlay) return this.overlay.render(cx);
    const tree = this.openFocusedSection(this.tree());
    focusStartedChat();
    this.followFocus(tree);
    this.followReady(tree);
    rememberPlaces(tree.checkouts);
    this.showPanel(tree, cx);
    this.refreshGit(cx, tree);
    publishSpaceColors(theme(), tree.folderOf);
    setAgentOrder([...tree.inbox, ...tree.rows.filter((r) => r.agent)].map((r) => r.agent.address));
    const body = this.width < 120 ? collapsedView(tree) : expandedView(tree, this);
    return v_flex().id("tree-root").relative().size_full().bg(theme().chrome)
      .on_size_change((size, cx) => { this.width = size.width; cx.notify(); })
      .on_window_mouse_move((event, cx) => this.dragOver(event, cx))
      .on_window_mouse_up("left", (event, cx) => this.drop(event, cx))
      .child(body)
      .when(Boolean(this.drag?.moving), (el) => el.child(dragLabel(theme(), this.drag)))
      .child(foldingEdge(this));
  }

  // One project is open at a time, or none; "No project" folds on its own.
  tree() {
    const projects = savedProjects();
    const closed = projects.map((project) => project.id).filter((id) => id !== this.openProject);
    return buildTree(this.git, this.firstPrompts, projects, new Set([...closed, ...(this.noProjectClosed ? [NO_PROJECT] : [])]), this.toggledStates);
  }

  // Focus moving to a chat hidden in a folded section (an inbox click, a key) opens that section,
  // then the folded state heading in it.
  // A chat just started takes focus before Herdr sees Claude in it, so it isn't in the tree yet:
  // the section is opened once it is.
  openFocusedSection(tree) {
    const pane = focused()?.pane ?? null;
    if (pane === this.lastFocusedPane || !tree.rows.some((row) => row.here || row.holdsFocus)) return tree;
    this.lastFocusedPane = pane;
    return this.openWhatHidesFocus(this.openWhatHidesFocus(this.closeProjectLeft(tree)));
  }

  // Focus moving to a chat in no project folds the open project, as moving into another project does.
  closeProjectLeft(tree) {
    if (!tree.rows.some((row) => row.zone === NO_PROJECT && (row.here || row.holdsFocus))) return tree;
    this.openProject = null;
    return this.tree();
  }

  openWhatHidesFocus(tree) {
    const holder = tree.rows.find((row) => row.holdsFocus);
    if (!holder) return tree;
    OPEN_FOLDED[holder.kind](this, holder);
    return this.tree();
  }

  // The project panel beside a project's main chat. What its chats last said is read again when
  // one of them changes state, and each minute.
  showPanel(tree, cx) {
    this.panelProject = projectToShow(tree.rows, this.panelProject);
    const facts = panelFacts(tree.rows, this.panelProject, (row) => this.portsOf(row), this.lastSaid, (row) => this.worktreesOf(row));
    publishPanel(facts);
    const wanted = panelWanted(facts);
    if (wanted !== this.panelShown) run(wanted ? "layout.show" : "layout.hide", { id: PANEL_ID });
    this.panelShown = wanted;
    const chats = panelChats(facts);
    const addresses = [...chats.map((chat) => chat.address), ...mainChatOf(tree.rows, this.panelProject)];
    const asked = JSON.stringify([chats.map((chat) => [chat.address, chat.state]), addresses]);
    if (asked === this.saidAsked || addresses.length === 0) return;
    this.saidAsked = asked;
    cx.spawn(async (cx) => {
      [this.lastSaid, this.workedIn] = await Promise.all([askLastSaid(addresses), askWorkedIn(addresses)]);
      cx.notify();
    });
  }

  // The worktrees a chat cd'd into besides its own checkout; the main checkout is where it reads.
  // An ended chat (no address) works nowhere.
  worktreesOf(row) {
    if (!row.address) return [];
    const machine = machineOfAddress(row.address);
    const checkouts = this.workedCheckouts(row.address).filter((checkout) => checkout.linked && checkout.top !== row.top);
    return checkouts.map((checkout) => ({ machine, top: checkout.top, branch: checkout.branch, changes: checkout.changes, pullRequest: this.git.pullRequest(machine, checkout.top) }));
  }

  workedCheckouts(address) {
    const checkouts = (this.workedIn[address] ?? []).map((folder) => this.git.checkout(machineOfAddress(address), folder)).filter(Boolean);
    return checkouts.filter((checkout, i) => checkouts.findIndex((other) => other.top === checkout.top) === i);
  }

  // What git and gh are asked about for the folders chats cd'd into, beside the sidebar's own.
  workedPlaces() {
    const addresses = Object.keys(this.workedIn);
    return {
      paths: addresses.flatMap((address) => this.workedIn[address].map((folder) => ({ machine: machineOfAddress(address), folder }))),
      tops: addresses.flatMap((address) => this.workedCheckouts(address).filter((checkout) => checkout.linked).map((checkout) => ({ machine: machineOfAddress(address), top: checkout.top }))),
    };
  }

  // Those the projects' chats made, for gh to tell about until they land or close: one the project
  // store already keeps as landed isn't asked again.
  openPullRequestsMade() {
    const chats = savedProjects().flatMap((project) => project.chats).filter((chat) => chat.session);
    const finished = new Set(chats.flatMap((chat) => chat.pullRequests ?? []).filter((pr) => FINISHED_PULL_REQUESTS.includes(pr.state)).map((pr) => pr.url));
    const made = chats.flatMap((chat) => (this.pullRequestsMade[chat.session] ?? []).map((url) => ({ machine: chat.machine ?? null, url })));
    return made.filter(({ url }) => !finished.has(url) && !FINISHED_PULL_REQUESTS.includes(this.git.pullRequestAt(url)?.state));
  }

  // A row's servers: those started in its chat's terminals, then those of its checkouts that no
  // terminal holds. A project's header is its main chat's.
  portsOf(row) {
    const address = row.kind === "project" ? row.main?.address : row.address;
    const ports = [...(this.ports[chatPortsKey(address)] ?? []), ...row.tops.flatMap((top) => this.ports[portsKey(row.machine, top)] ?? [])];
    return ports.filter((port, i) => ports.findIndex((other) => other.port === port.port) === i);
  }

  noProjectPullRequests() {
    return pullRequestsInNoProject(this.reviews?.mine ?? [], savedProjects(), this.pullRequestsMade);
  }

  followReady(tree) {
    const here = agents().find((agent) => agent.pane === focused()?.pane)?.address ?? null;
    followReady(tree.running, this.statusesBefore, here, Date.now());
    this.statusesBefore = Object.fromEntries(Object.entries(tree.running).map(([address, chat]) => [address, chat.status]));
  }

  // A report's label is still there for a moment after it was passed on.
  followAskedTabs(cx) {
    const requests = requestsToOpen();
    announceRequests(requests, this.tabRequests.map((request) => request.id));
    if (JSON.stringify(requests) !== JSON.stringify(this.tabRequests)) cx.notify();
    this.tabRequests = requests;
    for (const report of reportsToPass().filter(({ id }) => !this.reportsPassed.has(id))) {
      this.reportsPassed.add(report.id);
      cx.spawn(() => passReport(report));
    }
  }

  // A Claude opened since the last render joins the project of the pane focused before its own.
  // Those already running when the sidebar first draws are left where they are.
  followFocus(tree) {
    const pane = focused()?.pane;
    if (pane && this.focusTrail.at(-1) !== pane) this.focusTrail = [...this.focusTrail, pane].slice(-FOCUS_TRAIL_LENGTH);
    const now = agents();
    const fresh = this.seenAgents ? now.filter((agent) => !this.seenAgents.has(agent.address)) : [];
    if (fresh.length > 0) joinOpenersProject(fresh, this.focusTrail, tree.rows);
    this.seenAgents = new Set(now.map((agent) => agent.address));
  }

  refreshGit(cx, tree = this.tree()) {
    cx.spawn(async (cx) => {
      const worked = this.workedPlaces();
      if (!(await this.git.refresh([...tree.paths, ...worked.paths], [...tree.tops, ...worked.tops], [...openRememberedPullRequests(), ...this.openPullRequestsMade()]))) return;
      this.rememberPullRequests();
      cx.notify();
    });
  }

  refreshEachMinute(cx) {
    cx.spawn(async (cx) => {
      const tree = this.tree();
      keepJoinedChats(tree.rows);
      labelProjectChats();
      this.saidAsked = null;
      const made = askPullRequestsMade(savedProjects().flatMap((project) => project.chats).filter((chat) => chat.session).map((chat) => ({ machine: chat.machine ?? null, session: chat.session })));
      [this.cacheExpiries, this.firstPrompts, this.ports] = await Promise.all([askCacheExpiries(agents()), askFirstPrompts(agents()), askPorts(tree.tops), pullArtifacts(), rememberRunningChats(runningChats(tree)), forgetEmptyChats(runningChats(tree))]);
      this.pullRequestsMade = await made;
      this.rememberPullRequests();
      cx.notify();
    });
  }

  // After rememberRunningChats has saved, so neither overwrites the other.
  rememberPullRequests() {
    const projects = savedProjects();
    const seen = pullRequestsSeen(this.tree().rows, (row) => this.worktreesOf(row), (row) => this.pullRequestsMade[row.chat.session] ?? [], (url) => this.git.pullRequestAt(url));
    const remembered = rememberPullRequests(projects, seen);
    if (JSON.stringify(remembered) !== JSON.stringify(projects)) saveProjects(remembered);
  }

  refreshAccounts(cx) {
    cx.spawn(async (cx) => {
      this.accounts = await askAccounts(this.accountsOpen);
      cx.notify();
    });
  }

  // What changed since the answer before is said as a toast that opens the hub's Reviews; the
  // first answer only sets what "before" is.
  refreshReviews(cx) {
    cx.spawn(async (cx) => {
      const reviews = await askReviews();
      if (!reviews) return;
      const events = this.reviews ? reviewEvents(this.reviews, reviews) : [];
      for (const event of events) notify({ ...event, action: { name: "tree.reviews" } });
      this.reviews = reviews;
      cx.notify();
    });
  }

  refreshAtuinSync(cx) {
    cx.spawn(async (cx) => {
      const problems = await checkAtuinSync();
      if (!problems) return;
      announce(this.atuinProblems, problems);
      this.atuinProblems = problems;
      cx.notify();
    });
  }

  refreshGcloud(cx) {
    cx.spawn(async (cx) => this.updateGcloud(cx));
  }

  async updateGcloud(cx) {
    const status = await checkGcloud();
    announceGcloud(this.gcloud, status);
    this.gcloud = status;
    cx.notify();
  }

  // One at a time: a second gcloud would wait on the same browser sign-in.
  signInToGcloud(cx) {
    if (this.gcloudSigningIn) return;
    this.gcloudSigningIn = true;
    cx.spawn(async (cx) => {
      try {
        await signIn();
      } finally {
        this.gcloudSigningIn = false;
        await this.updateGcloud(cx);
      }
    });
  }

  async receiveCommands(cx) {
    for (;;) {
      const command = await nextCommand();
      TREE_COMMANDS[command]?.(this, cx);
      cx.notify();
    }
  }

  toggle() {
    run("layout.resize", { id: "sidebar", px: this.width < 120 ? EXPANDED_WIDTH : COLLAPSED_WIDTH });
  }

  // A press saves where it landed; when the focus has since moved some other way, the next
  // press starts from wherever the focus is now. Walking only the inbox skips the tree.
  walk(step, inboxOnly) {
    const tree = this.tree();
    const cursor = this.cursor?.pane === focused()?.pane && (!inboxOnly || this.cursor.inbox) ? this.cursor : null;
    const list = inboxOnly ? cursor?.inbox ?? tree.inbox : tree.rows;
    const row = nextStop(list, cursor, step);
    if (!row) return;
    land(row);
    this.cursor = { key: row.key, pane: focused()?.pane, inbox: inboxOnly ? list : null };
  }

  // The key works on the focused checkout, which no row draws.
  stepToShell() {
    const stop = shellStop(this.tree().checkouts, this.leftAgent);
    if (!stop) return;
    this.leftAgent = agents().find((agent) => agent.pane === focused()?.pane)?.address ?? this.leftAgent;
    if (stop.newTab) run("tab.new", stop.newTab);
    else land({ target: stop });
  }

  // cmd+n: a new chat beside the focused one, in its project, else in no project; the picker asks
  // on which machine and in which repository.
  newChat() {
    const zone = this.tree().rows.find((row) => row.here && row.agent)?.zone;
    if (zone && zone !== NO_PROJECT) askChatIn(zone);
    else askLooseChat();
  }

  jumpToAttention() {
    const row = latestAttention(this.tree());
    if (row) land(row);
  }

  // A press on a chat becomes a drag once the pointer has moved a few pixels with the button held;
  // its name then follows the pointer.
  press(row, event) {
    this.drag = { row, from: event.position, moving: false, pointer: null, zones: {}, over: null };
  }

  dragOver(event, cx) {
    if (!this.drag || event.pressed_button !== "left") return;
    const { x, y } = this.drag.from;
    if (!this.drag.moving && Math.hypot(event.position.x - x, event.position.y - y) < DRAG_START_PX) return;
    this.drag.moving = true;
    this.drag.pointer = event.local_position;
    cx.notify();
  }

  // A drop zone the pointer moves over says where it is, to light it and to be found on release.
  overZone(zone, bounds, cx) {
    if (!this.drag?.moving) return;
    this.drag.zones[zone] = bounds;
    if (this.drag.over !== zone) cx.notify();
    this.drag.over = zone;
  }

  // Released inside a project, the chat moves there; in "No project", out of its project. Where it
  // lands is read from the release itself, so nothing a hover left behind decides it.
  drop(event, cx) {
    const { drag } = this;
    this.drag = null;
    if (!drag?.moving) return;
    dragEndedAt = Date.now();
    cx.notify();
    const zone = Object.keys(drag.zones).find((key) => contains(drag.zones[key], event.position));
    const projectId = zone === NO_PROJECT ? null : zone;
    if (zone === undefined || projectId === (drag.row.projectId ?? null)) return;
    moveToProject(drag.row.chat ?? chatOfAgent(drag.row.agent), projectId);
  }
}

const DRAG_START_PX = 4;
const FOCUS_TRAIL_LENGTH = 8;

// A drag released over a row is no click on it.
let dragEndedAt = 0;

function justDragged() {
  return Date.now() - dragEndedAt < 300;
}

function contains(bounds, point) {
  return point.x >= bounds.x && point.x <= bounds.x + bounds.width && point.y >= bounds.y && point.y <= bounds.y + bounds.height;
}

// The dragged chat's name, beside the pointer and clear of it, so what's under it still lights.
function dragLabel(t, drag) {
  const { row, pointer } = drag;
  const title = row.agent ? agentTitle(row.agent) : row.chat.title;
  return div().absolute().left(pointer.x + 14).top(pointer.y + 10).max_w(220).h(26).px(10).flex().items_center()
    .rounded(6).border_1().border_color(t.border).bg(t.popover).text_size(12.5).text_color(t.foreground)
    .child(div().truncate().child(title));
}

// The running chats' titles as drawn and their spaces, by address, for projects to remember once they end,
// and their sessions to be read, in folded projects too; a session without a tab has a name and no space.
export function runningChats(tree) {
  const rows = tree.rows.flatMap((row) => (row.kind === "project" ? [row.main, ...row.inside].filter(Boolean) : [row]));
  const running = rows.filter((row) => row.chat && (row.agent || row.kind === "session"));
  return Object.fromEntries(running.map((row) => [row.address, row.agent ? { title: agentTitle(row.agent), space: row.agent.space } : { title: row.name }]));
}

// What keys.json sends this mod: shift+up/down walk the tree and inbox, ctrl+shift+j/k the inbox
// alone, as herdr's agent panel, ctrl+shift+i goes to whoever most recently wants you, cmd+n starts
// a chat and cmd+shift+n a shell, and the keys mod's prefix sends shell: the focused checkout's terminal, and back.
// What opens each kind of folded row.
const OPEN_FOLDED = {
  project: (view, row) => { view.openProject = row.project.id; },
  loose: (view) => { view.noProjectClosed = false; },
  state: (view, row) => toggleStateHeading(view, row),
};

const TREE_COMMANDS = {
  toggle: (view) => view.toggle(),
  next: (view) => view.walk(1, false),
  previous: (view) => view.walk(-1, false),
  "inbox-next": (view) => view.walk(1, true),
  "inbox-previous": (view) => view.walk(-1, true),
  attention: (view) => view.jumpToAttention(),
  "new-chat": (view) => view.newChat(),
  "new-shell": () => askPlace({ start: "shell", title: "New shell" }, focusedPlace()),
  "pick-place": () => pickPlace(),
  "toggle-panel": () => togglePanel(),
  shell: (view) => view.stepToShell(),
  reviews: () => openReviews(),
  "open-page": () => openNewestPage(),
  "gcloud-sign-in": (view, cx) => view.signInToGcloud(cx),
};

// Double-clicking the divider folds or unfolds the sidebar elsewhere; the layout's divider takes
// no clicks from mods, so a strip along this side of it does.
function foldingEdge(view) {
  return div().id("tree-folding-edge").absolute().top(0).bottom(0).right(0).w(4).cursor_col_resize()
    .on_mouse_down("left", (event, cx) => {
      cx.stop_propagation();
      if (event.click_count === 2) view.toggle();
    });
}

function land(row) {
  if (row.target.resume) resumeChat(row.target.resume);
  else if (row.target.newChat) askChatIn(row.target.newChat);
  else if (row.target.giveSpace) giveSpace(row.target.giveSpace);
  else if (row.target.terminal) run("agent.focus", { terminal: row.target.terminal });
  else if (row.target.pane) run("pane.focus", { pane: row.target.pane });
  else run("space.select", { id: row.target.space });
}

function expandedView(tree, view) {
  const t = theme();
  return v_flex().size_full().min_h(0)
    .child(v_flex().id("tree-rows").flex_1().min_h(0).pb(6).gap(1).overflow_y_scrollbar()
      .children(sections(t, tree.rows, view)))
    .when(tree.inbox.length > 0, (el) => el.child(inbox(t, tree.inbox, view)))
    .children(view.tabRequests.map((request) => requestShelf(t, request)))
    .when(view.atuinProblems.length > 0, (el) => el.child(atuinSyncShelf(t, view.atuinProblems)))
    .when(view.gcloud.login === "signed-out", (el) => el.child(signInShelf(t, view.gcloudSigningIn, (_e, cx) => { view.signInToGcloud(cx); cx.notify(); })))
    .when(view.gcloud.unshared.length > 0, (el) => el.child(unsharedShelf(t, view.gcloud.unshared)))
    .when(view.noProjectPullRequests().length > 0, (el) => el.child(noProjectShelf(t, view.noProjectPullRequests(), view.noProjectPullRequestsOpen, (_e, cx) => { view.noProjectPullRequestsOpen = !view.noProjectPullRequestsOpen; cx.notify(); })))
    .when(view.reviews && hasReviews(view.reviews), (el) => el.child(reviewsShelf(t, view.reviews)))
    .when(view.accounts.length > 0, (el) => el.child(accountsShelf(t, view.accounts, view.accountsOpen, (_e, cx) => { view.accountsOpen = !view.accountsOpen; view.refreshAccounts(cx); cx.notify(); })));
}

// A chat's ports are those of every checkout it works in.
function withPorts(row, view) {
  return { ...row, ports: view.portsOf(row) };
}

const ROW_VIEWS = {
  agent: (t, row, view) => movable(view, row, agentRow(t, withPorts(row, view), view.cacheExpiries[row.agent.address])),
  session: (t, row, view) => sessionRow(t, withPorts(row, view)),
  projects: (t, _row, view) => projectsHeader(t, view),
  project: (t, row, view) => projectRow(t, withPorts(row, view), view),
  chat: (t, row, view) => movable(view, row, endedChatRow(t, row)),
  state: (t, row, view) => stateRow(t, row, view),
  loose: (t, row, view) => looseRow(t, row, view),
  shell: (t, row) => shellRow(t, row),
};

// Each section, a project or "No project", is one place to drop a chat.
function sections(t, rows, view) {
  const [header, ...inside] = rows;
  const zones = [...new Set(inside.map((row) => row.zone))];
  const blocks = zones.map((zone) => sectionBlock(t, view, zone, inside.filter((row) => row.zone === zone)));
  return [ROW_VIEWS[header.kind](t, header, view), ...blocks];
}

// An open project's states and chats hang under its name, on a line down from its icon, as
// Linear's nested lists, so the next project reads as its sibling and not as one more chat.
function sectionBlock(t, view, zone, [head, ...rest]) {
  const drawn = (rows) => rows.map((row) => ROW_VIEWS[row.kind](t, row, view));
  const block = dropZone(t, view, zone).children(drawn([head]));
  if (head.kind !== "project" || rest.length === 0) return block.children(drawn(rest));
  return block.child(v_flex().gap(2).pb(4).ml(INSET + 7).border_l_1().border_color(t.border).children(drawn(rest)));
}

// GPUI takes colours only as values; an unlit zone keeps its border's room so nothing shifts.
const TRANSPARENT = "#00000000";

function dropZone(t, view, zone) {
  const lit = view.drag?.moving && view.drag.over === zone;
  return v_flex().id(`tree-zone-${zone}`).gap(2).flex_none().rounded(6).border_1().border_color(lit ? t.accent : TRANSPARENT)
    .on_mouse_move((event, cx) => view.overZone(zone, event.bounds, cx))
    .when(lit, (el) => el.bg(t.hover));
}

// A chat can be dragged onto a project, or right-clicked for the same moves.
function movable(view, row, element) {
  return element
    .on_mouse_down("left", (event) => view.press(row, event))
    .on_mouse_down("right", (_e, cx) => { cx.stop_propagation(); openProjectMenu(chatMenu(row)); })
    .when(view.drag?.moving && view.drag.row.key === row.key, (el) => el.opacity(0.5));
}

function chatMenu(row) {
  if (!row.chat) return { menu: "running", chat: chatOfAgent(row.agent), projectId: null };
  return { menu: row.agent ? "running" : "ended", chat: row.chat, projectId: row.projectId };
}

// The section's title, and the way to a new project, started where you are.
function projectsHeader(t, view) {
  return h_flex().h(20).mt(10).pl(INSET).pr(INSET - 4).gap(8).flex_none().items_center()
    .child(div().flex_none().text_size(11).font_medium().text_color(t.dim).child("Projects"))
    .child(div().flex_1().h(1).bg(t.border))
    .child(iconButton(t, "tree-new-project", "New project")
      .on_click((_e, cx) => { cx.stop_propagation(); askProjectName({ ask: "new-project" }); })
      .child(svg(`${ICONS}/plus.svg`).size(11).text_color(t.dim)));
}

// A project's header is its main chat: its status where an agent's is, the project's name, and,
// folded, what it hides; + starts another chat in it. A click opens it, closing the one open, and
// lands on its main chat; the chevron only opens or closes it.
function projectRow(t, row, view) {
  const toggle = (_e, cx) => {
    cx.stop_propagation();
    view.openProject = row.closed ? row.project.id : null;
    cx.notify();
  };
  const open = (_e, cx) => {
    if (justDragged()) return;
    view.openProject = row.project.id;
    land(row);
    cx.notify();
  };
  return h_flex().id(`tree-${row.key}`).h(32).mt(6).pl(INSET).pr(INSET - 4).gap(10).flex_none().items_center().cursor_pointer()
    .when(row.here, (el) => el.bg(t.selected)).hover((s) => s.bg(t.hover)).on_click(open)
    .on_mouse_down("right", (_e, cx) => { cx.stop_propagation(); openProjectMenu({ menu: "project", projectId: row.project.id }); })
    .tooltip(row.agent ? `${row.project.name} · main chat: ${agentTitle(row.agent)}` : `${row.project.name} · ${row.chat ? "click to resume its main chat" : "click to start its main chat"}`)
    .child(row.agent ? agentIcon(t, row) : h_flex().w(16).flex_none().justify_center().child(endedMark(t)))
    .child(div().flex_1().min_w(0).truncate().text_size(TITLE_SIZE).font_semibold().text_color(row.agent ? t.foreground : t.muted).child(row.project.name))
    .when(Boolean(row.folded), (el) => el.child(foldedMark(t, row.folded)))
    .when(row.ports.length > 0, (el) => el.child(portsMark(t, row)))
    .child(iconButton(t, `tree-new-chat-${row.project.id}`, "New chat in this project")
      .on_click((_e, cx) => { cx.stop_propagation(); askChatIn(row.project.id); })
      .child(svg(`${ICONS}/plus.svg`).size(11).text_color(t.dim)))
    .child(h_flex().id(`tree-project-chevron-${row.project.id}`).size(20).flex_none().rounded(4).items_center().justify_center()
      .hover((s) => s.bg(t.input)).on_click(toggle)
      .child(svg(`${ICONS}/${row.closed ? "chevron-right" : "chevron-down"}.svg`).size(12).text_color(t.dim)));
}

// A chat whose Claude has ended: dim, with the title it last had and where it ran; a click brings it back.
// A space with no agent in it: its name, its machine and folder; a click goes there.
function shellRow(t, row) {
  return rowSurface(t, row, chatLine())
    .child(h_flex().w(16).flex_none().justify_center().child(svg(`${ICONS}/terminal.svg`).size(13).text_color(t.dim)))
    .child(v_flex().flex_1().min_w(0)
      .child(div().h(22).truncate().text_size(TITLE_SIZE).text_color(receded(t)).child(row.name))
      .child(h_flex().h(18).child(machineAnd(t, row.machine, null, [row.folder]))));
}

function endedChatRow(t, row) {
  return rowSurface(t, row, chatLine())
    .tooltip(`${row.chat.title} · ended · click to resume`)
    .child(h_flex().w(16).flex_none().justify_center().child(endedMark(t)))
    .child(v_flex().flex_1().min_w(0)
      .child(div().h(22).truncate().text_size(TITLE_SIZE).text_color(t.dim).child(row.chat.title))
      .child(h_flex().h(18).child(placeLine(t, { machine: row.chat.machine, chat: row.chat }))));
}

// A chat's line, inset from the sidebar's edges with rounded corners as Linear's list rows, its
// text still at the sidebar's inset.
function chatLine() {
  return h_flex().h(CHAT_HEIGHT).mx(ROW_INSET).px(INSET - ROW_INSET).gap(10).items_center().rounded(6);
}

const ROW_INSET = 6;

function toggleStateHeading(view, row) {
  if (view.toggledStates.has(row.key)) view.toggledStates.delete(row.key);
  else view.toggledStates.add(row.key);
}

// A state's heading as Claude desktop's, drawn as Linear's list headings: no mark (its chats show
// theirs), its name from the icons' column so it stands apart from the titles, and its count and
// chevron in the chevrons' column, as wide as a chat's line. A click folds it.
function stateRow(t, row, view) {
  const toggle = (_e, cx) => {
    toggleStateHeading(view, row);
    cx.notify();
  };
  return h_flex().id(`tree-${row.key}`).h(28).mt(8).mx(ROW_INSET).pl(INSET - ROW_INSET).pr(INSET - ROW_INSET - 4).gap(8)
    .flex_none().items_center().rounded(6).cursor_pointer().hover((s) => s.bg(t.hover)).on_click(toggle)
    .child(div().flex_1().min_w(0).truncate().text_size(12).font_medium().text_color(t.muted).child(row.label))
    .child(div().flex_none().text_size(11.5).text_color(t.dim).child(String(row.count)))
    .child(h_flex().size(20).flex_none().items_center().justify_center()
      .child(svg(`${ICONS}/${row.closed ? "chevron-right" : "chevron-down"}.svg`).size(12).text_color(t.dim)));
}

const FOLDED_MARKS = {
  blocked: { color: "blocked", mark: (t) => div().size(6).rounded(3).bg(t.blocked) },
  working: { color: "working", mark: (t) => div().size(6).rounded(3).bg(t.working) },
  done: { color: "done", mark: (t) => svg(`${ICONS}/circle-check.svg`).size(11).text_color(t.done) },
};

// What a folded section hides: its most pressing state's mark and how many chats are in it.
function foldedMark(t, folded) {
  const look = FOLDED_MARKS[folded.state];
  return h_flex().id(`tree-folded-${folded.state}`).flex_none().gap(4).items_center().tooltip(folded.label)
    .child(look.mark(t))
    .child(div().text_size(11.5).text_color(t[look.color]).child(String(folded.count)));
}

// The Claudes in no project, under a heading as the projects' own: its name and a rule to the edge,
// set well apart from the projects above. A click folds it; folded, it says what waits.
function looseRow(t, row, view) {
  const toggle = (_e, cx) => {
    view.noProjectClosed = !row.closed;
    cx.notify();
  };
  return h_flex().id("tree-no-project").h(20).mt(24).pl(INSET).pr(INSET - 4).gap(8).flex_none().items_center()
    .cursor_pointer().on_click(toggle)
    .child(div().flex_none().text_size(11).font_medium().text_color(t.dim).child("No project"))
    .child(div().flex_1().h(1).bg(t.border))
    .when(Boolean(row.folded), (el) => el.child(foldedMark(t, row.folded)))
    .child(iconButton(t, "tree-new-loose-chat", "New chat in no project")
      .on_click((_e, cx) => { cx.stop_propagation(); askLooseChat(); })
      .child(svg(`${ICONS}/plus.svg`).size(11).text_color(t.dim)))
    .child(iconButton(t, "tree-no-project-chevron", row.closed ? "Show" : "Hide")
      .child(svg(`${ICONS}/${row.closed ? "chevron-right" : "chevron-down"}.svg`).size(11).text_color(t.dim)));
}

function endedMark(t) {
  return div().size(8).rounded(4).border(1).border_color(t.dim);
}

// A chat: its status, title and time, and under them where it runs with its pull request,
// uncommitted changes and ports.
function agentRow(t, row, cacheExpiresAt) {
  const { agent } = row;
  const recedes = row.state === "idle" && !row.here;
  return rowSurface(t, row, chatLine())
    .child(agentIcon(t, row))
    .child(v_flex().flex_1().min_w(0)
      .child(h_flex().h(22).gap(8).items_center()
        .child(div().id(`tree-title-${row.key}`).flex_1().min_w(0).truncate().text_size(TITLE_SIZE)
          .text_color(recedes ? receded(t) : t.foreground)
          .tooltip(`${agentTitle(agent)} · ${row.spaceName} › ${agent.tab_name}`)
          .child(withoutTicket(agentTitle(agent), row.branch)))
        .when(agent.pinned, (el) => el.child(svg(`${ICONS}/pin.svg`).size(11).flex_none().text_color(t.dim)))
        .child(statusTime(t, agent, cacheExpiresAt)))
      .child(h_flex().h(18).gap(8).items_center()
        .child(placeLine(t, row))
        .child(h_flex().flex_none().gap(1).mr(-4)
          .when(Boolean(row.pullRequest), (el) => el.child(pullRequestMark(t, row)))
          .when(Boolean(row.changes), (el) => el.child(changesMark(t, row)))
          .when(row.ports.length > 0, (el) => el.child(portsMark(t, row))))));
}

// A chat's title and its place line, with no gap between them.
const CHAT_HEIGHT = 44;

// Where a chat runs, "devbox · pickitoo · ENG-7284": its machine in the machine's colour, its
// repository, and its ticket off the default branch. An ended chat says the folder it ran in.
function placeLine(t, row) {
  const work = row.branch && !DEFAULT_BRANCHES.includes(row.branch) ? ticketOf(row.branch) : null;
  const where = row.repo ?? row.chat?.folder.split("/").pop();
  return machineAnd(t, row.machine, where, [work]);
}

// "devbox · pickitoo · …": the machine and the repository each in its colour, then the rest dim.
function machineAnd(t, machine, repo, rest) {
  return h_flex().flex_1().min_w(0).text_size(META_SIZE)
    .child(div().flex_none().text_color(machineColor(machine)).child(machine ?? LOCAL))
    .when(Boolean(repo), (el) => el.child(div().min_w(0).truncate().text_color(repoColor(repo)).child(` · ${repo}`)))
    .child(div().min_w(0).truncate().text_color(t.dim).child(rest.filter(Boolean).map((part) => ` · ${part}`).join("")));
}

const LOCAL = "local";
const DEFAULT_BRANCHES = ["main", "master"];

// A chat's state; a ready one's check is the button that says you have reviewed it.
function agentIcon(t, row) {
  const icon = h_flex().id(`tree-icon-${row.key}`).w(16).flex_none().justify_center()
    .child(BUBBLE_ICONS[row.state](t, row.here));
  if (row.state !== "done") return icon.tooltip(bubbleTooltip(row.agent, row.state));
  return icon.h(20).rounded(4).cursor_pointer().hover((s) => s.bg(t.input)).tooltip(`${agentTitle(row.agent)} · Ready for review · click when reviewed`)
    .on_click((_e, cx) => { cx.stop_propagation(); dismissReady(row.agent.address); cx.notify(); });
}

// How long a working agent has worked; an idle one says nothing, its icon is enough.
// A cache about to expire takes the slot: replying after it rewrites the whole context.
function statusTime(t, agent, cacheExpiresAt) {
  const expiring = minutesUntil(cacheExpiresAt);
  if (agent.status === "working") return timer(t, agent, t.working, "Working since", tabOf(agent)?.working_since, workingFor(agent));
  if (expiring !== null) return cacheMark(t, agent, expiring);
  return div();
}

// A time with the clock time it counts from on hover: "Working since 14:32".
function timer(t, agent, color, label, since, text) {
  return div().id(`tree-time-${agent.address}`).flex_none().text_size(11.5).text_color(color)
    .when(Boolean(since), (el) => el.tooltip(`${label} ${clockTime(since)}`))
    .child(text);
}

// 14:32 today, else "Nov 8 14:32".
function clockTime(at) {
  const date = new Date(at);
  const time = `${String(date.getHours()).padStart(2, "0")}:${String(date.getMinutes()).padStart(2, "0")}`;
  if (date.toDateString() === new Date().toDateString()) return time;
  return `${MONTHS[date.getMonth()]} ${date.getDate()} ${time}`;
}

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

const CACHE_WARNING_MINUTES = 10;

// Whole minutes left within the warning window, else null.
function minutesUntil(expiresAt) {
  const left = Math.ceil(((expiresAt ?? 0) - Date.now()) / 60000);
  return left > 0 && left <= CACHE_WARNING_MINUTES ? left : null;
}

function cacheMark(t, agent, minutes) {
  return h_flex().id(`tree-cache-${agent.address}`).flex_none().gap(3).items_center().text_size(11.5).text_color(t.ansi3)
    .tooltip(`Prompt cache expires in ${minutes} min; a reply after that rewrites the whole context`)
    .child(svg(`${ICONS}/clock.svg`).size(11).text_color(t.ansi3))
    .child(div().child(`${minutes}m`));
}

// An agent's session no space shows: its status, name (dim only while idle, as a chat's) and
// folder; a click gives it a space.
function sessionRow(t, row) {
  return chatLine().id(`tree-${row.key}`).flex_none().cursor_pointer()
    .hover((s) => s.bg(t.hover)).tooltip(SESSION_TOOLTIP).on_click(() => giveSpace(row))
    .child(h_flex().w(16).flex_none().justify_center().child(BUBBLE_ICONS[row.state](t, false)))
    .child(v_flex().flex_1().min_w(0)
      .child(div().h(22).truncate().text_size(TITLE_SIZE).text_color(row.state === "idle" ? receded(t) : t.foreground).child(row.name))
      .child(h_flex().h(18).gap(8).items_center()
        .child(machineAnd(t, row.machine, null, [row.folder, "no tab yet"]))
        .when(row.ports.length > 0, (el) => el.child(portsMark(t, row)))));
}

const SESSION_TOOLTIP = "Started without a tab · click to give it a space";

// An icon's hit box: wider than the icon and lit on hover. Themes paint hover, selected and border
// alike, so the row's own hover hides them; input is a step lighter. The trailing -4px margin lines
// the last icon up with the time above.
function iconButton(t, id, tooltip) {
  return h_flex().id(id).size(18).flex_none().rounded(4).items_center().justify_center().cursor_pointer()
    .hover((s) => s.bg(t.input)).tooltip(tooltip);
}

// One icon in its state's colour, red while checks fail; it opens where the pull request is
// reviewed (openReview).
function pullRequestMark(t, row) {
  const { number, state, review, checks } = row.pullRequest;
  const color = checks === "failing" ? t.ansi1 : t[PULL_REQUEST_COLORS[state]] ?? t.dim;
  const facts = [`#${number} ${state}`, checks ? `checks ${checks}` : null, review ? "open in Linear" : null];
  return iconButton(t, `tree-pr-${row.key}`, facts.filter(Boolean).join(" · "))
    .on_click((_e, cx) => { cx.stop_propagation(); openReview(cx, row.machine ?? null, row.pullRequest); })
    .child(svg("mods/tree/git-pull-request.svg").size(11).text_color(color));
}

// One globe however many ports; a click lists them at the pointer (the ports mod, sized by its
// 31px rows and 5px padding), each opening on localhost.
function portsMark(t, row) {
  return iconButton(t, `tree-ports-${row.key}`, `Listening on ${row.ports.map((p) => `:${p.port}`).join(" ")}`)
    .on_click((_e, cx) => { cx.stop_propagation(); openOverlay({ mod: "ports", kind: "popup", width: 240, height: row.ports.length * 31 + 10, props: { ports: row.ports } }); })
    .child(svg("mods/tree/globe.svg").size(11).text_color(t.muted));
}

// Uncommitted changes as an amber dot, counted on hover; a click opens Reviewer on them.
function changesMark(t, row) {
  const { added, removed } = row.changes;
  return iconButton(t, `tree-changes-${row.key}`, `+${added} −${removed} · ${REVIEW_TOOLTIP}`)
    .on_click((_e, cx) => { cx.stop_propagation(); land(row); showReview(); })
    .child(div().size(6).rounded(3).bg(t.ansi3));
}

// The keys mod's prefix popup binds it (ctrl+\ r), which keys() can't see.
const REVIEW_TOOLTIP = "review in hunk  ⌃\\ r";

// Reviews open in hunk, in a pane beside the tab's (the keys mod's hunk-open).
function showReview() {
  run("keys.hunk-open");
}

// "ENG-3957 per-product sends" over a branch on ENG-3957 reads "per-product sends": the line
// below names the ticket.
function withoutTicket(title, branch) {
  const ticket = branch ? ticketOf(branch) : "";
  const lead = title.match(/^([A-Za-z]+-\d+)\b[\s:·-]*(.+)/);
  return lead && lead[1].toUpperCase() === ticket ? lead[2] : title;
}

function agentTitle(agent) {
  return agent.title || agent.program?.name || "agent";
}

// The inbox as t3code's shelves: a header with a count that folds it.
function inbox(t, rows, view) {
  const head = h_flex().id("tree-inbox-head").h(32).flex_none().px(INSET).gap(8).items_center().cursor_pointer().hover((s) => s.bg(t.hover))
    .on_click((_e, cx) => { view.inboxOpen = !view.inboxOpen; cx.notify(); })
    .child(div().flex_1().text_size(12).font_medium().text_color(t.dim).child("Inbox"))
    .child(div().text_size(11.5).text_color(t.dim).child(String(rows.length)))
    .child(svg(`${ICONS}/${view.inboxOpen ? "chevron-down" : "chevron-right"}.svg`).size(12).text_color(t.dim));
  return v_flex().flex_none().max_h(320).border_t(1).border_color(t.border)
    .child(head)
    .when(view.inboxOpen, (el) => el.child(v_flex().id("tree-inbox").flex_none().h(inboxHeight(rows)).gap(1).overflow_y_scrollbar()
      .children(rows.map((row) => inboxCard(t, row)))));
}

// A scrolling list takes no height from its rows, so it's given theirs, up to five cards.
const INBOX_CARD_HEIGHT = 50;

function inboxHeight(rows) {
  return Math.min(5, rows.length) * (INBOX_CARD_HEIGHT + 1);
}

function inboxCard(t, row) {
  const { agent } = row;
  return rowSurface(t, row, v_flex().h(INBOX_CARD_HEIGHT).px(INSET).justify_center())
    .child(h_flex().h(22).gap(8).items_center()
      .child(div().flex_1().min_w(0).truncate().text_size(TITLE_SIZE).text_color(t.foreground).child(agentTitle(agent)))
      .when(agent.pinned, (el) => el.child(svg(`${ICONS}/pin.svg`).size(11).flex_none().text_color(t.dim)))
      .child(statusSlot(t, agent)))
    .child(div().h(18).truncate().text_size(META_SIZE).text_color(t.dim).child(whereAgentIs(row)));
}

// The inbox mixes machines, so another machine's agent leads with its name.
function whereAgentIs(row) {
  return [row.machine, row.spaceName, row.agent.tab_name].filter(Boolean).join(" · ");
}

// One row's surface: hover, the focused row's highlight, and a click that lands on it.
function rowSurface(t, row, element) {
  return element.id(`tree-${row.key}`).flex_none().cursor_pointer()
    .when(row.here, (el) => el.bg(t.selected))
    .hover((s) => s.bg(t.hover))
    .on_click(() => { if (!justDragged()) land(row); });
}

// t3code's status slot: what needs a look as its icon in its colour (the word on hover), with how
// long a working one has worked; else how long since anything changed.
const STATUS = {
  working: { label: "Working", color: "working", icon: null },
  blocked: { label: "Needs you", color: "blocked", icon: null },
  done: { label: "Ready for review", color: "done", icon: "circle-check.svg" },
};

// A terminal's braille spinner lying flat, a raised block sliding along three cells, its frames
// swapped on the app's clock: an svg's spin() turns at about 30 fps, which visibly steps.
const SPINNER_FRAMES = ["⣤⣀⣀", "⣀⣤⣀", "⣀⣀⣤", "⣀⣤⣀"];
// An idle agent: the same cells, still and dim.
const SPINNER_AT_REST = "⣀⣀⣀";
// An agent waiting for you: braille's question sign (⠦) between resting cells, off for a beat.
const QUESTION_FRAMES = ["⣀⠦⣀", "⣀⠦⣀", "⣀⠦⣀", "⣀⣀⣀"];

function waitingQuestion(t, size) {
  return div().text_size(size).text_color(t.blocked).frames(QUESTION_FRAMES, 350);
}

function workingSpinner(t, size) {
  return div().text_size(size).text_color(t.working).frames(SPINNER_FRAMES, 220);
}

function statusSlot(t, agent) {
  const status = STATUS[agent.status];
  if (!status) return div().flex_none().text_size(11.5).text_color(t.dim).child(sinceChange(agent));
  const icon = agent.status === "working" ? workingSpinner(t, 10)
    : agent.status === "blocked" ? waitingQuestion(t, 10)
    : status.icon ? svg(`${ICONS}/${status.icon}`).size(11).text_color(t[status.color])
    : div().size(6).rounded(3).bg(t[status.color]);
  return h_flex().id(`tree-status-${agent.address}`).flex_none().gap(4).items_center().text_size(11.5).text_color(t[status.color])
    .tooltip(status.label)
    .child(icon)
    .when(agent.status === "working", (el) => el.child(div().child(workingFor(agent))));
}

// t3code's working timer, to the minute: the minute tick redraws it without a timer of its own.
function workingFor(agent) {
  const since = tabOf(agent)?.working_since;
  if (!since) return "";
  return Date.now() - since < 60000 ? "<1m" : age(since);
}

function sinceChange(agent) {
  const changedAt = tabOf(agent)?.changed_at;
  return changedAt ? age(changedAt) : "";
}

function tabOf(agent) {
  return spaces().flatMap((s) => s.tabs).find((x) => x.id === agent.tab);
}

const PULL_REQUEST_COLORS = { open: "ansi2", draft: "dim", merged: "ansi5", closed: "ansi1" };

// herdr's compact sidebar: the expanded one's chats as one icon each, their status, under a rule
// per section; every icon one size and the focused row lit full width.
function collapsedView(tree) {
  const t = theme();
  return v_flex().id("tree-collapsed").size_full().pt(4).pb(8).overflow_y_scrollbar()
    .children(tree.rows.map((row) => COLLAPSED_VIEWS[row.kind](t, row)));
}

const COLLAPSED_ICON_SIZE = 20;

const COLLAPSED_ICONS = {
  project: (t, row) => (row.agent ? BUBBLE_ICONS[row.state](t, row.here) : endedMark(t)),
  chat: (t) => endedMark(t),
  agent: (t, row) => BUBBLE_ICONS[row.state](t, row.here),
};

const COLLAPSED_TOOLTIPS = {
  project: (row) => row.project.name,
  chat: (row) => `${row.chat.title} · ended · click to resume`,
  agent: (row) => bubbleTooltip(row.agent, row.state),
};

// A section starts under a rule; its name is a column too narrow for. Its states go unsaid: the icons are them.
function collapsedRule(t) {
  return div().flex_none().h(1).mx(8).mt(12).bg(t.border);
}

const COLLAPSED_VIEWS = { projects: collapsedRule, loose: collapsedRule, state: () => div(), agent: collapsedRow, session: collapsedSession, project: collapsedRow, chat: collapsedRow, shell: () => div() };

function collapsedSession(t, row) {
  return h_flex().id(`tree-collapsed-${row.key}`).w_full().h(28).flex_none().items_center().justify_center().cursor_pointer()
    .tooltip(`${row.name} · ${SESSION_TOOLTIP}`).hover((s) => s.bg(t.hover)).on_click(() => giveSpace(row))
    .child(h_flex().size(COLLAPSED_ICON_SIZE).items_center().justify_center().child(BUBBLE_ICONS[row.state](t, false)));
}

function collapsedRow(t, row) {
  return h_flex().id(`tree-collapsed-${row.key}`).w_full().h(28).flex_none().items_center().justify_center().cursor_pointer()
    .when(row.kind === "project", (el) => el.mt(8))
    .tooltip(COLLAPSED_TOOLTIPS[row.kind](row))
    .when(row.here, (el) => el.bg(t.selected))
    .hover((s) => s.bg(t.hover))
    .on_click(() => land(row))
    .child(h_flex().size(COLLAPSED_ICON_SIZE).items_center().justify_center().child(COLLAPSED_ICONS[row.kind](t, row)));
}

function bubbleTooltip(agent, state) {
  const status = STATUS[state];
  return status ? `${agentTitle(agent)} · ${status.label}` : agentTitle(agent);
}

// The row you're on lights its icon, as its background; a status colour stays its own.
function lit(t, here) {
  return here ? t.foreground : t.dim;
}

const BUBBLE_ICONS = {
  working: (t) => workingSpinner(t, 11),
  blocked: (t) => waitingQuestion(t, 11),
  done: (t) => svg(`${ICONS}/circle-check.svg`).size(16).text_color(t.done),
  idle: (t, here) => div().text_size(11).text_color(lit(t, here)).child(SPINNER_AT_REST),
};

// A label with its shortcut as bound now (keys.json), e.g. "Settings  ⌘,"; herdr's old status bar
// read the palette key the same way. Mods can't share files, so the tree, tab bar and top row each
// keep a copy.
const KEY_GLYPHS = { cmd: "⌘", ctrl: "⌃", shift: "⇧", alt: "⌥", option: "⌥" };

function withKey(label, action) {
  const bound = keys().find((k) => k.action === action);
  if (!bound) return label;
  const parts = bound.keys.endsWith("--") ? [...bound.keys.slice(0, -2).split("-"), "-"] : bound.keys.split("-");
  return `${label}  ${parts.map((p) => KEY_GLYPHS[p] ?? p.toUpperCase()).join("")}`;
}

// An idle row's title: a step under the foreground. The theme's muted is too dark to read at a glance.
function receded(t) {
  return `${t.foreground}99`;
}

// Timers keep running while the window is hidden (herdr 0.1.18); polling then only costs CPU.
function windowShown() {
  return window()?.visible !== false;
}

const FINISHED_PULL_REQUESTS = ["merged", "closed"];

// Remembered pull requests not yet merged or closed, asked of gh on their chat's machine.
function openRememberedPullRequests() {
  const chats = savedProjects().flatMap((project) => project.chats);
  return chats.flatMap((chat) => (chat.pullRequests ?? []).filter((pr) => pr.state === "open" || pr.state === "draft").map((pr) => ({ machine: chat.machine ?? null, url: pr.url })));
}

// "papulab/t4s" runs on papulab; "t4s" here.
function machineOfAddress(address) {
  const [, machine = null] = address.split("/").reverse();
  return machine;
}
