#!/usr/bin/env bash
# The tree's globe on another machine's checkout: its ports are read on that machine when ssh
# reaches it, and opening one first carries all the checkout's ports to this Mac's localhost
# (Google sign-in only works there). Runs tree/ports.js and the ports mod in node with "herdr"
# stubbed: lsof's answers are canned and ssh is recorded, not run.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
mods=$dotfiles/herdr-app/.config/herdr-app/mods
scratch=$(mktemp -d /tmp/herdr-app-ports.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/herdr.mjs" <<'STUB'
export const calls = [];
export const opened = [];
export const notices = [];
export const state = { sshCode: 0, popup: {} };
export const notify = (n) => notices.push(n.title);
export const theme = () => ({});
export const props = () => state.popup;
export const closeOverlay = () => { state.openedBeforeClose = opened.length; };
export const home = () => "/Users/me";
// devbox: the chat t4, and a shell beside it in its tab (t5) running a server.
export const agents = () => [{ address: "devbox/t4", pane: "pb" }];
export const panes = () => [{ pane: "pb", tab: "tab1", terminal: "devbox/t4" }, { pane: "pa", tab: "tab1", terminal: "devbox/t5" }];
export const terminals = () => [{ address: "devbox/t4", status: "idle" }, { address: "devbox/t5", status: null }];
export const machines = () => [{ name: "devbox" }, { name: "lab" }, { name: "gone" }];
export const hc = async () => ({ code: 0, stderr: "", stdout: JSON.stringify({ machines: [
  { name: "devbox", target: "devbox", via: false }, { name: "lab", target: "fly ssh", via: true }, { name: "gone", target: "gone", via: false }] }) });
// lsof on each machine: a server per checkout, an agent, and a process outside any checkout.
const LISTENING = {
  mac: "p1\ncnode\nn*:5173\np2\ncclaude\nn127.0.0.1:9000\n",
  devbox: "p7\ncnode\nn*:8103\nn[::1]:8103\np8\ncjava\nn127.0.0.1:8104\np9\ncother\nn*:7000\n",
};
const FOLDERS = {
  mac: "p1\nn/Users/me/js\n",
  devbox: "p7\nn/home/me/js/web\np8\nn/home/me/js\np9\nn/\n",
};
export const exec = async (command, args, options = {}) => {
  calls.push({ command, args, on: options.on ?? null });
  if (command === "sh" && args[1].includes("HC_TERMINAL_ID")) return { code: 0, stdout: options.on === "devbox" ? "7 \n8 t5\n9 \n" : "1 \n", stderr: "" };
  if (command === "sh") return { code: state.sshCode, stdout: "", stderr: "" };
  if (options.on === "gone") throw new Error("unreachable");
  const answers = args.includes("cwd") ? FOLDERS : LISTENING;
  return { code: 0, stdout: answers[options.on ?? "mac"], stderr: "" };
};
STUB
printf 'export class View {}\nexport const div = () => ({});\nexport const svg = () => ({});\nexport const h_flex = () => ({});\nexport const v_flex = () => ({});\n' > "$scratch/gpui.mjs"

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({ resolve: (s, c, n) => stubs[s] ? { url: "file://$scratch/" + stubs[s], shortCircuit: true } : n(s, c) });
const { askPorts, portsKey, chatPortsKey } = await import("$mods/tree/ports.js");
const { default: Ports } = await import("$mods/ports/main.js");
const { calls, opened, notices, state } = await import("herdr");

const ports = await askPorts([
  { machine: null, top: "/Users/me/js" }, { machine: "devbox", top: "/home/me/js" },
  { machine: "lab", top: "/home/me/js" }, { machine: "gone", top: "/home/me/js" }]);
assert.deepEqual(ports, {
  [portsKey(null, "/Users/me/js")]: [{ port: 5173, command: "node", ssh: null }],
  [portsKey("devbox", "/home/me/js")]: [{ port: 8103, command: "node", ssh: "devbox" }],
  [chatPortsKey("devbox/t4")]: [{ port: 8104, command: "java", ssh: "devbox" }],
}, "this Mac's and an ssh machine's ports, by checkout, but one started in a shell in a chat's tab is that chat's alone; a machine without ssh or out of reach has none");
assert.ok(!calls.some((c) => c.on === "lab"), "a machine no ssh reaches is not asked");

const cx = { open_url: (url) => opened.push(url), spawn: (work) => work(cx) };
const sshCalls = () => calls.filter((c) => c.command === "sh" && c.args.includes("ssh"));
const open = async (popup, entry) => { state.popup = { ports: popup }; new Ports().open(entry, cx); await new Promise((r) => setTimeout(r, 10)); };

const mac = ports[portsKey(null, "/Users/me/js")];
await open(mac, mac[0]);
assert.deepEqual(opened, ["http://localhost:5173"], "this Mac's port opens as it is");
assert.equal(sshCalls().length, 0, "and starts no ssh");

const box = ports[portsKey("devbox", "/home/me/js")];
await open(box, box[0]);
assert.equal(opened.at(-1), "http://localhost:8103", "another machine's port opens on localhost");
assert.equal(state.openedBeforeClose, 2, "and the popup closes only after, since closing it ends its work");
assert.deepEqual(sshCalls()[0].args.slice(3), ["ssh", "-f", "-o", "BatchMode=yes", "-o", "ControlPath=none", "-L", "8103:localhost:8103", "devbox", "sleep", "3600"],
  "after one ssh carries all the checkout's ports");

await open([{ port: 4983, command: "MainThread", ssh: "devbox" }], { port: 4983, command: "MainThread", ssh: "devbox" });
assert.equal(opened.at(-1), "https://local.drizzle.studio", "Drizzle Studio's port opens its page, which calls the port carried to localhost");

state.sshCode = 255;
await open(box, box[0]);
assert.equal(opened.length, 3, "nothing opens when ssh cannot connect");
assert.deepEqual(notices, ["No ports from devbox"], "and a notice says so");
console.log("ok herdr-app ports");
TEST
node "$scratch/test.mjs"
