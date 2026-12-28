// The project panel, as Claude desktop's beside a chat: while a project's main chat is focused,
// what the whole project holds — what needs you, what works, and its chats' pull requests, changes
// and servers. The sidebar works it out (panelFacts) and shares it; a copy of this mod docked on
// the right of the tree layout (PANEL_ID, props { panel: true }) draws it.
import { div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, shared, setShared, theme, openOverlay } from "herdr";
import { ticketOf, openReview } from "./git.js";
import { machineColor, repoColor } from "./colors.js";
import { STATES, stateOf } from "./projects.js";
import { dismissReady } from "./ready.js";
import { giveSpace } from "./chats.js";

export const PANEL_ID = "project-panel";
const FACTS = "tree.panel";
const FOLDED = "tree.panel-folded";
const LANDED_OPEN = "tree.panel-landed-open";

// What the panel tells about the project whose main chat is focused; null when none is.
// rows: the sidebar's (model.js); portsOf(row): a chat's servers' ports; lastSaid: said.js's;
// worktreesOf(row): the worktrees it works in besides its own, { machine, top, branch, changes, pullRequest }.
export function panelFacts(rows, projectId, portsOf, lastSaid, worktreesOf) {
  const header = rows.find((row) => row.kind === "project" && row.project.id === projectId);
  if (!header) return null;
  // The main chat runs wherever it was started (the dotfiles, a checkout left on an old branch), so
  // its place isn't the project's work: pull requests, changes and servers are its other chats' and
  // those of the worktrees it (its subagents) worked in.
  const main = header.main ? [header.main] : [];
  const chats = [...header.inside.flatMap((row) => placesOf(row, worktreesOf)), ...main.flatMap((row) => worktreePlaces(row, worktreesOf))];
  const remembered = [...main, ...header.inside].flatMap(rememberedPlaces);
  const running = header.inside.filter((row) => row.kind !== "chat");
  const card = (row) => cardOf(row, lastSaid, [...placesOf(row, worktreesOf), ...rememberedPlaces(row)]);
  return {
    project: { id: header.project.id, name: header.project.name },
    counts: countsOf(header.inside),
    needsYou: NEEDING_YOU.flatMap((state) => newestFirst(running.filter((row) => row.state === state))).map(card),
    working: newestFirst(running.filter((row) => row.state === "working")).map(card),
    idle: newestFirst(running.filter((row) => row.state === "idle")).map(card),
    pullRequests: pullRequestsOf([...chats, ...remembered]),
    landed: landedOf([...chats, ...remembered]),
    changes: changesOf(chats),
    servers: serversOf(chats, portsOf),
  };
}

// { chatId: [pullRequest] } of every project's chats, for the project store to remember
// (rememberPullRequests): those where each works now, those it opened or edited (madeBy, urls), and
// those kept, as gh last told (pullRequestAt).
export function pullRequestsSeen(rows, worktreesOf, madeBy, pullRequestAt) {
  const headers = rows.filter((row) => row.kind === "project");
  // As in panelFacts: the main chat's own checkout isn't the project's work, its worktrees are.
  const mains = headers.map((header) => header.main).filter((row) => row?.chat).map((row) => [row, worktreePlaces(row, worktreesOf)]);
  const others = headers.flatMap((header) => header.inside).filter((row) => row.chat).map((row) => [row, placesOf(row, worktreesOf)]);
  return Object.fromEntries([...mains, ...others].map(([row, places]) => [row.chat.id, [
    ...(row.chat.pullRequests ?? []).map((pr) => pullRequestAt(pr.url) ?? pr),
    ...places.map((place) => place.pullRequest).filter(Boolean),
    ...madeBy(row).map(pullRequestAt).filter(Boolean),
  ]]));
}

// The chats the panel shows a card for, whose last words are worth reading.
export function panelChats(facts) {
  return facts ? [...facts.needsYou, ...facts.working, ...facts.idle] : [];
}

// The project told about: the one whose main chat has the focus. With the focus on no chat (a
// terminal beside it), the one told about before stays.
export function projectToShow(rows, before) {
  const header = rows.find((row) => row.kind === "project" && row.here);
  if (header) return header.project.id;
  return rows.some((row) => row.here || row.holdsFocus) ? null : before;
}

// A project's main chat, while it runs, whose transcripts say where it worked.
export function mainChatOf(rows, projectId) {
  const main = rows.find((row) => row.kind === "project" && row.project.id === projectId)?.main;
  return main?.address ? [main.address] : [];
}

export function publishPanel(facts) {
  if (JSON.stringify(facts) !== JSON.stringify(shared(FACTS))) setShared(FACTS, facts);
}

// Shown while there is a project to tell about, unless you folded it away (togglePanel).
export function panelWanted(facts) {
  return facts !== null && shared(FOLDED) !== true;
}

export function togglePanel() {
  setShared(FOLDED, shared(FOLDED) !== true);
}

// "4m", "2h", "3d" since a time in ms.
export function age(since) {
  const minutes = Math.floor((Date.now() - since) / 60000);
  if (minutes < 1) return "now";
  if (minutes < 60) return `${minutes}m`;
  if (minutes < 60 * 24) return `${Math.floor(minutes / 60)}h`;
  return `${Math.floor(minutes / (60 * 24))}d`;
}

export class ProjectPanel {
  render() {
    const t = theme();
    const facts = shared(FACTS);
    if (!facts) return div().size_full();
    const sections = SECTIONS.filter((section) => section.items(facts).length > 0);
    const chats = sections.filter((section) => section.area === "chats");
    const work = sections.filter((section) => section.area === "work");
    return v_flex().id("project-panel").size_full().min_h(0).text_color(t.foreground)
      .child(heading(t, facts))
      .when(chats.length > 0, (el) => el.child(chatsArea(t, facts, chats)))
      .when(sections.length === 0, (el) => el.child(div().px(18).pt(16).text_size(12.5).text_color(t.dim).child("Nothing else runs in this project yet.")))
      .when(work.length > 0, (el) => el.child(v_flex().flex_none().pb(14)
        .when(chats.length > 0, (area) => area.border_t(1).border_color(t.border))
        .children(work.map((section) => sectionView(t, facts, section)))));
  }
}

const NEEDING_YOU = ["blocked", "done"];
const DEFAULT_BRANCHES = ["main", "master"];
const LOCAL = "local";

function placeOf(row) {
  const ticket = row.branch && !DEFAULT_BRANCHES.includes(row.branch) ? ticketOf(row.branch) : null;
  return { machine: row.machine ?? null, repo: row.repo ?? row.chat?.folder.split("/").pop() ?? null, ticket };
}

function titleOf(row) {
  return row.agent?.title || row.chat?.title || row.name || "agent";
}

// How to land on a chat: its address, and for a session without a tab (kind "session") the
// terminal and machine to give it one.
function wayTo(row) {
  return row.kind === "session" ? { address: row.address, terminal: row.terminal, machine: row.machine ?? null } : { address: row.address };
}

function newestFirst(rows) {
  return [...rows].sort((a, b) => (b.changedAt ?? 0) - (a.changedAt ?? 0));
}

function countsOf(rows) {
  return STATES.map(([state]) => ({ state, count: rows.filter((row) => stateOf(row) === state).length })).filter((c) => c.count > 0);
}

// A chat where it was started, then as if in each worktree it works in.
function placesOf(row, worktreesOf) {
  return [row, ...worktreePlaces(row, worktreesOf)];
}

function worktreePlaces(row, worktreesOf) {
  return worktreesOf(row).map((worktree) => ({ ...row, ...worktree, tops: [worktree.top] }));
}

// A chat as if in each pull request its project record keeps.
function rememberedPlaces(row) {
  return (row.chat?.pullRequests ?? []).map((pullRequest) => ({ ...row, pullRequest }));
}

// Its pull request still to land, wherever it works or worked, else the one where it was started.
function cardOf(row, lastSaid, places) {
  const withPullRequest = places.find((place) => PULL_REQUEST_ORDER.includes(place.pullRequest?.state)) ?? row;
  return { ...wayTo(row), title: titleOf(row), ...placeOf(row), state: row.state, changedAt: row.changedAt || null, said: lastSaid[row.address] ?? null, pullRequest: pullRequestOf(withPullRequest) };
}

// machine is where gh is asked for its Linear review, when that isn't known yet (openReview).
function pullRequestOf(row) {
  const pr = row.pullRequest;
  return pr ? { number: pr.number, title: pr.title, state: pr.state, checks: pr.checks ?? null, url: pr.url, review: pr.review ?? null, machine: row.machine ?? null } : null;
}

// Only those still to land: a merged one is a checkout's past, still on its chat's card.
const PULL_REQUEST_ORDER = ["open", "draft"];

function pullRequestsOf(chats) {
  const found = chats.filter((row) => PULL_REQUEST_ORDER.includes(row.pullRequest?.state)).map((row) => ({ ...pullRequestOf(row), address: row.address ?? null }));
  return onePer(found, (pr) => pr.url).sort((a, b) => PULL_REQUEST_ORDER.indexOf(a.state) - PULL_REQUEST_ORDER.indexOf(b.state));
}

// Merged and closed ones, newest first, to keep an eye on once they land.
const LANDED = ["merged", "closed"];

function landedOf(chats) {
  const found = chats.filter((row) => LANDED.includes(row.pullRequest?.state)).map((row) => ({ ...pullRequestOf(row), address: row.address ?? null }));
  return onePer(found, (pr) => pr.url).sort((a, b) => b.number - a.number);
}

function changesOf(chats) {
  const found = chats.filter((row) => row.changes && row.top).map((row) => ({ name: row.top.split("/").pop(), machine: row.machine ?? null, top: row.top, ...row.changes, ...wayTo(row) }));
  return onePer(found, (c) => `${c.machine}:${c.top}`);
}

function serversOf(chats, portsOf) {
  const found = chats.filter((row) => row.tops).flatMap((row) => portsOf(row).map((port) => ({ ...port, machine: row.machine ?? null, chat: titleOf(row) })));
  return onePer(found, (s) => `${s.machine}:${s.port}`).sort((a, b) => a.port - b.port);
}

function onePer(items, keyOf) {
  return items.filter((item, i) => items.findIndex((other) => keyOf(other) === keyOf(item)) === i);
}

// The panel's sections, top to bottom; one with nothing in it isn't drawn. The chats scroll on
// their own (area "chats"), so the work under them stays in view however many there are. One that
// folds (folds: the shared key of whether it's open) starts folded and, open, shows its newest few.
const SECTIONS = [
  { title: "Needs you", area: "chats", items: (facts) => facts.needsYou, view: chatCard, folds: null },
  { title: "Working", area: "chats", items: (facts) => facts.working, view: chatCard, folds: null },
  { title: "Idle", area: "chats", items: (facts) => facts.idle, view: chatCard, folds: null },
  { title: "Pull requests", area: "work", items: (facts) => facts.pullRequests, view: pullRequestLine, folds: null },
  { title: "Merged and closed", area: "work", items: (facts) => facts.landed, view: pullRequestLine, folds: LANDED_OPEN },
  { title: "Changes", area: "work", items: (facts) => facts.changes, view: changesLine, folds: null },
  { title: "Servers", area: "work", items: (facts) => facts.servers, view: serverLine, folds: null },
];
const MOST_FOLDED_SHOWN = 10;

// As tall as its chats, shrinking to scroll once the panel runs out of room. overflow_y_scrollbar()
// would wrap it, and its sizing would never reach the panel's layout.
function chatsArea(t, facts, chats) {
  return v_flex().id("project-panel-chats").flex_shrink(1).min_h(0).overflow_y_scroll().pb(10)
    .children(chats.map((section) => sectionView(t, facts, section)));
}

const STATE_WORDS = { blocked: "needs you", working: "working", done: "to review", idle: "idle", ended: "ended" };
const STATE_COLORS = { blocked: "blocked", working: "working", done: "done", idle: "dim", ended: "dim" };

function heading(t, facts) {
  return v_flex().px(18).pt(14).pb(12).gap(2).border_b(1).border_color(t.border)
    .child(h_flex().items_center()
      .child(div().flex_1().min_w(0).truncate().text_size(16).font_semibold().child(facts.project.name))
      .child(h_flex().id("project-panel-fold").size(20).rounded(4).items_center().justify_center().cursor_pointer()
        .hover((s) => s.bg(t.input)).tooltip("Hide the project panel  ⌘.").on_click(() => togglePanel())
        .child(div().text_size(13).text_color(t.dim).child("×"))))
    .when(facts.counts.length > 0, (el) => el.child(h_flex().pt(8).gap(6).flex_wrap().children(facts.counts.map((c) => countChip(t, c)))));
}

function countChip(t, { state, count }) {
  return h_flex().h(20).px(8).gap(5).items_center().rounded(10).bg(t.raised).text_size(11.5).text_color(t.muted)
    .child(stateDot(t, state))
    .child(`${count} ${STATE_WORDS[state]}`);
}

function stateDot(t, state) {
  return div().size(7).flex_none().rounded(4).bg(t[STATE_COLORS[state]]);
}

// "devbox · pickitoo · ENG-7284": the machine and repository in their colours.
function placeText(t, place) {
  const dim = (text) => div().flex_none().text_color(t.dim).child(text);
  return h_flex().min_w(0).text_size(12)
    .child(div().flex_none().text_color(machineColor(place.machine)).child(place.machine ?? LOCAL))
    .when(Boolean(place.repo), (el) => el.child(dim(" · ")).child(div().min_w(0).truncate().text_color(repoColor(place.repo)).child(place.repo)))
    .when(Boolean(place.ticket), (el) => el.child(dim(` · ${place.ticket}`)));
}

function sectionView(t, facts, { title, items, view, folds }) {
  const list = items(facts);
  const open = !folds || shared(folds) === true;
  const shown = folds ? list.slice(0, MOST_FOLDED_SHOWN) : list;
  return v_flex().px(18).pt(14)
    .child(h_flex().id(`project-panel-section-${title}`).pb(8).gap(6).items_center()
      .child(div().flex_1().text_size(11.5).font_semibold().text_color(t.dim).child(title.toUpperCase()))
      .child(div().text_size(11.5).text_color(t.dim).child(String(list.length)))
      .when(Boolean(folds), (el) => el.cursor_pointer().on_click(() => setShared(folds, !open))
        .child(svg(`mods/workspace-chrome/${open ? "chevron-down" : "chevron-right"}.svg`).size(12).text_color(t.dim))))
    .when(open, (el) => el.children(shown.map((item) => view(t, item))));
}

// A chat to act on: what it last said, and the way to it, its pull request, or its review done.
function chatCard(t, chat) {
  return v_flex().id(`project-panel-chat-${chat.address}`).mb(8).px(12).py(10).gap(2).rounded(8)
    .border_1().border_color(t.border).bg(t.raised).cursor_pointer().hover((s) => s.bg(t.hover))
    .on_click(() => openChat(chat))
    .child(h_flex().gap(8).items_center()
      .child(stateDot(t, chat.state))
      .child(div().flex_1().min_w(0).truncate().text_size(13).font_semibold().child(chat.title))
      .when(Boolean(chat.changedAt), (el) => el.child(div().flex_none().text_size(11.5).text_color(t.dim).child(age(chat.changedAt)))))
    .child(placeText(t, chat))
    .when(Boolean(chat.said), (el) => el.child(div().pt(6).text_size(12.5).text_color(t.muted).child(chat.said)))
    .child(h_flex().pt(8).gap(6).children(cardButtons(t, chat)));
}

function cardButtons(t, chat) {
  const buttons = [button(t, `project-panel-open-${chat.address}`, "Open", () => openChat(chat))];
  if (chat.pullRequest) buttons.push(button(t, `project-panel-pr-${chat.address}`, `PR #${chat.pullRequest.number}`, (cx) => openReview(cx, chat.pullRequest.machine, chat.pullRequest)));
  if (chat.state === "done") buttons.push(button(t, `project-panel-reviewed-${chat.address}`, "✓ Reviewed", () => dismissReady(chat.address)));
  return buttons;
}

function button(t, id, text, act) {
  return h_flex().id(id).h(24).px(10).items_center().rounded(6).border_1().border_color(t.border).bg(t.hover)
    .text_size(12).cursor_pointer().hover((s) => s.bg(t.input))
    .on_click((_e, cx) => { cx.stop_propagation(); act(cx); })
    .child(text);
}

// An icon says its state, leaving the title the room: an open one's is red while checks fail and
// amber while they run; the tooltip says it in words.
const PULL_REQUEST_LOOKS = { open: ["git-pull-request", "open", "ansi2"], draft: ["git-pull-request", "draft", "dim"], merged: ["git-merge", "merged", "ansi5"], closed: ["git-pull-request-closed", "closed", "ansi1"] };
const CHECK_LOOKS = { failing: ["checks failing", "ansi1"], running: ["checks running", "blocked"] };

function pullRequestLine(t, pr) {
  const [icon, stateWord, stateColor] = PULL_REQUEST_LOOKS[pr.state] ?? ["git-pull-request", pr.state, "dim"];
  const [word, color] = (pr.state === "open" || pr.state === "draft") && pr.checks ? CHECK_LOOKS[pr.checks] : [stateWord, stateColor];
  return listLine(t, `project-panel-pr-line-${pr.number}`, (_e, cx) => openReview(cx, pr.machine, pr)).tooltip(`#${pr.number} ${word}`)
    .child(svg(`mods/tree/${icon}.svg`).size(12).flex_none().text_color(t[color]))
    .child(div().flex_none().text_size(12).text_color(t.dim).child(`#${pr.number}`))
    .child(div().flex_1().min_w(0).truncate().text_size(12.5).child(pr.title));
}

// A click lands on its chat and opens the review of its changes, as the sidebar's amber dot.
function changesLine(t, change) {
  return listLine(t, `project-panel-changes-${change.machine}-${change.top}`, () => { openChat(change); run("keys.hunk-open"); })
    .child(div().flex_1().min_w(0).truncate().text_size(12.5).child(change.name))
    .child(div().flex_none().text_size(11.5).text_color(machineColor(change.machine)).child(change.machine ?? LOCAL))
    .child(div().flex_none().text_size(11.5).text_color(t.ansi2).child(`+${change.added}`))
    .child(div().flex_none().text_size(11.5).text_color(t.ansi1).child(`−${change.removed}`));
}

// A click opens it on localhost, through the ports mod as the sidebar's globe does.
function serverLine(t, server) {
  return listLine(t, `project-panel-server-${server.machine}-${server.port}`, () => openOverlay({ mod: "ports", kind: "popup", width: 240, height: 41, props: { ports: [server] } }))
    .child(svg("mods/tree/globe.svg").size(11).flex_none().text_color(t.muted))
    .child(div().flex_1().min_w(0).truncate().text_size(12.5).child(server.chat))
    .child(div().flex_none().text_size(11.5).text_color(machineColor(server.machine)).child(server.machine ?? LOCAL))
    .child(div().flex_none().text_size(11.5).text_color(t.dim).child(`:${server.port}`));
}

function listLine(t, id, act) {
  return h_flex().id(id).h(30).mx(-6).px(6).gap(9).items_center().rounded(6).cursor_pointer().hover((s) => s.bg(t.hover)).on_click(act);
}

function openChat(chat) {
  if (chat.terminal) giveSpace(chat);
  else run("agent.focus", { terminal: chat.address });
}
