// What chats ask to run on another machine (agents/.local/bin/herdr-tab), and what it reports back.
// Only this computer knows every machine, so both pass through here, as labels on the terminals. A
// request waits as a shelf in the sidebar until you allow or refuse it in a dialog that shows the
// whole command: what misleads a chat on one machine would else run on another, or here beside your
// logged-in browser.
import { div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, hc, notify, openOverlay, closeOverlay, props, shared, setShared, terminals, theme } from "herdr";
import { startInNewTab } from "./chats.js";
import { PROJECT_LABEL } from "./projects.js";

const REQUEST_LABEL = "herdr.open-tab";
const REPORT_LABEL = "herdr.report";
// { address: asker } of what was started. Kept here, not as a label: anything on a machine can write
// those, and a report is typed into the asker.
const ASKERS = "tree.askers";
// What herdr-tab calls this computer, which has no name in Herdr.
const THIS_COMPUTER = "mac";

// The requests waiting: { id, asker, title, project, machine, folder, command }, asker the chat's address.
export function requestsToOpen() {
  return terminals().filter((t) => t.state === "live").map(requestOf).filter(Boolean);
}

// A toast for each request not in before (ids).
export function announceRequests(requests, before) {
  for (const request of requests.filter(({ id }) => !before.includes(id))) {
    notify({ title: `A chat asks to run something on ${machineWords(request)}`, body: `${request.title}: see the bottom of the sidebar.`, level: "info" });
  }
}

export function requestShelf(t, request) {
  return v_flex().id(`tree-asked-tab-${request.id}`).flex_none().border_t(1).border_color(t.border).px(16).py(8).gap(2)
    .cursor_pointer().hover((s) => s.bg(t.hover)).on_click(() => openOverlay({ mod: "tree", kind: "dialog", width: 640, height: 460, props: { askedTab: request } }))
    .child(div().text_size(12).font_medium().text_color(t.blocked).child(`Asks to run on ${machineWords(request)}`))
    .child(div().truncate().text_size(11.5).text_color(t.blocked).child(request.title));
}

// The reports waiting: { id, from, text }, from the address of what reports.
export function reportsToPass() {
  return terminals().map(reportOf).filter(Boolean);
}

// Typed into the chat that asked for what reports; anything else's report goes nowhere.
export async function passReport({ from, text }) {
  await hc(["label", from, `${REPORT_LABEL}=`]);
  const asker = askers()[from];
  if (!asker) return;
  const sent = await hc(["send", asker, `Report from ${from}, which you asked for:\n${text}`]);
  if (sent.code !== 0) notify({ title: "A report didn't arrive", body: `${from} to ${asker}: ${sent.stderr.trim()}`, level: "error" });
}

// Allowed, it starts in the chat's project; the chat hears only of a failure, as what it started reports itself.
export async function allowRequest(request) {
  await forgetRequest(request);
  const { address, error } = await startRequest(request);
  if (error) await tellAsker(request, `herdr-tab: it did not start on ${machineWords(request)}: ${error}`);
  else rememberAsker(address, request.asker);
}

export async function refuseRequest(request) {
  await forgetRequest(request);
  await tellAsker(request, `herdr-tab: the user refused to start this on ${machineWords(request)}.`);
}

export class AskedTabDialog {
  constructor(request) {
    this.request = request;
  }

  render() {
    const t = theme();
    const { title, asker, folder } = this.request;
    const answer = (act) => (_e, cx) => {
      const overlay = props().overlay;
      cx.spawn(async () => { await act(this.request); closeOverlay(overlay); });
    };
    const button = (id, text, primary, act) => h_flex().id(id).h(32).px(14).items_center()
      .border_1().border_color(primary ? t.solid : t.input).bg(primary ? t.solid : t.raised)
      .text_color(primary ? t.solid_foreground : t.foreground).text_size(12.5).font_medium().cursor_pointer()
      .hover((s) => s.opacity(0.88)).on_click(answer(act)).child(text);
    return v_flex().id("asked-tab").size_full().min_h(0).p(18).gap(10).bg(t.popover).text_color(t.foreground)
      .child(div().flex_none().text_size(15).font_semibold().child(`Run this on ${machineWords(this.request)}?`))
      .child(div().flex_none().text_size(12.5).text_color(t.muted).child(`Asked by ${title} (${asker}), to run in ${folder || "the home folder"}`))
      .child(v_flex().id("asked-tab-command").flex_1().min_h(0).p(10).rounded(6).bg(t.background).overflow_y_scrollbar()
        .children(commandLines(this.request).map((line) => div().flex_none().text_size(12.5).child(line || " "))))
      .child(h_flex().flex_none().gap(8).justify_end()
        .child(button("asked-tab-refuse", "Refuse", false, refuseRequest))
        .child(button("asked-tab-allow", "Allow", true, allowRequest)));
  }
}

function requestOf(terminal) {
  const { id, machine, folder, command } = labelled(terminal, REQUEST_LABEL);
  const isRequest = [id, machine, folder].every(isText) && Array.isArray(command) && command.length > 0 && command.every(isText);
  return isRequest ? { id, machine, folder, command, asker: terminal.address, title: terminal.title || terminal.address, project: terminal.labels[PROJECT_LABEL] ?? null } : null;
}

function reportOf(terminal) {
  const { id, text } = labelled(terminal, REPORT_LABEL);
  return [id, text].every(isText) ? { id, text, from: terminal.address } : null;
}

// A label's fields; any program on a machine can write it, so what isn't an object has none.
function labelled(terminal, label) {
  try {
    return JSON.parse(terminal.labels?.[label] || "{}") ?? {};
  } catch {
    return {};
  }
}

function isText(value) {
  return typeof value === "string";
}

function machineWords({ machine }) {
  return machine === THIS_COMPUTER ? "this Mac" : machine;
}

// The whole command, a word with spaces in it quoted, a line of text each.
function commandLines({ command }) {
  return command.map((word) => (/^\S+$/.test(word) ? word : `"${word}"`)).join(" ").split("\n");
}

async function startRequest({ asker, project, machine, folder, command }) {
  const on = machine === THIS_COMPUTER ? null : machine;
  const found = await findFolder(on, folder);
  if (found.error) return found;
  const labels = project ? ["--label", `${PROJECT_LABEL}=${project}`] : [];
  const argv = ["zsh", "-lic", 'exec "$@"', "zsh", "env", `HERDR_ASKED_BY=${asker}`, ...command];
  return startInNewTab({ machine: on, folder: found.path, space: null }, labels, argv);
}

// { path } of the folder on the machine, from its home, or { error }: no such folder or machine.
async function findFolder(machine, folder) {
  try {
    const found = await exec("sh", ["-c", 'cd && cd "$1" && pwd', "sh", folder || "."], { on: machine });
    return found.code === 0 ? { path: found.stdout.trim() } : { error: found.stderr.trim() };
  } catch (error) {
    return { error: String(error) };
  }
}

function askers() {
  return shared(ASKERS) ?? {};
}

// Those of terminals gone are let go.
function rememberAsker(address, asker) {
  const known = new Set(terminals().map((t) => t.address));
  const kept = Object.entries(askers()).filter(([started]) => known.has(started));
  setShared(ASKERS, Object.fromEntries([...kept, [address, asker]]));
}

function forgetRequest({ asker }) {
  return hc(["label", asker, `${REQUEST_LABEL}=`]);
}

function tellAsker({ asker }, words) {
  return hc(["send", asker, words]);
}
