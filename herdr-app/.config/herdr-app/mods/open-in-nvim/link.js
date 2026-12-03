// Ctrl/Cmd-click on a file path (src/app.rs:42:7) opens it in the Neovim already running in the
// same tab, at that line and column, and focuses its pane. With no Neovim there, Herdr opens it.
// A page under ~/artifacts clicked in another machine's terminal opens this Mac's copy.
import { exec, hc, home, notify, panes, run } from "herdr";

// A page in a home's ~/artifacts, as an agent prints it: "~/artifacts/js/plan.html" or the full path.
// The click brings the sentence's closing punctuation along ("plan.html."), which is no part of it.
const ARTIFACT = /^(?:~|\/home\/[^/]+|\/Users\/[^/]+)\/artifacts\/(.+?)[.,;:)]*$/;
const FETCH_MS = 20000;

// Neovim can't show these; the usual opener can.
const NOT_TEXT = /\.(png|jpe?g|gif|webp|pdf|ico|zip|gz)$/i;

/** @type {import("herdr").HandleLink} */
export async function handleLink({ link, source }) {
  const page = source.machine && link.kind === "file" ? link.raw.match(ARTIFACT)?.[1] : null;
  if (page) return openArtifact(page, source.machine);
  if (link.kind !== "file" || !link.path || NOT_TEXT.test(link.path)) return "pass";
  const nvim = nvimInTab(source.tab);
  if (!nvim || !(await isFile(link.path))) return "pass";
  const opened = await openInNvim(nvim.terminal, link.path, position(link.raw));
  if (!opened) return "pass";
  run("pane.focus", { pane: nvim.pane });
  return "handled";
}

// The tree copies each machine's ~/artifacts here every minute (mods/tree/artifacts.js); a page
// clicked before its minute is fetched alone.
async function openArtifact(page, machine) {
  const here = `${home()}/artifacts/${page}`;
  if (!(await isFile(here))) await fetchArtifact(page, machine, here);
  if (await isFile(here)) await exec("open", [here]);
  else notify({ title: "Page not found", body: `${machine} has no ~/artifacts/${page}, or ssh could not reach it.`, level: "error" });
  return "handled";
}

async function fetchArtifact(page, machine, here) {
  const ssh = await sshNameOf(machine);
  if (!ssh) return;
  notify({ title: `Fetching from ${machine}…`, body: page, level: "info" });
  await exec("mkdir", ["-p", here.slice(0, here.lastIndexOf("/"))]);
  await exec("rsync", ["-a", `${ssh}:artifacts/${page}`, here], { timeout: FETCH_MS }).catch(() => null);
}

// A machine reached through herdr-core alone has no ssh to copy over.
async function sshNameOf(machine) {
  const listed = JSON.parse((await hc(["machine", "ls", "--json"])).stdout).machines;
  const found = listed.find((m) => m.name === machine);
  return found && !found.via ? found.target : null;
}

function nvimInTab(tab) {
  return panes().find((p) => p.tab === tab && p.program?.key === "nvim");
}

async function isFile(path) {
  return (await exec("test", ["-f", path])).code === 0;
}

// The line and column from a diagnostic suffix: "file.rs:42" or "file.rs:42:7".
function position(raw) {
  const match = raw.match(/:(\d+)(?::(\d+))?\D*$/);
  return { line: Number(match?.[1] ?? 0), column: Number(match?.[2] ?? 1) };
}

// Neovim listens on a socket named after its terminal (nvim/lua/plugins/smart-splits.lua).
async function openInNvim(terminal, path, { line, column }) {
  const socket = `${home()}/.local/state/nvim/hc/${terminal}.sock`;
  const jump = line > 0 ? ` .. execute('call cursor(${line}, ${column})')` : "";
  const expression = `execute('edit ' .. fnameescape(${vimString(path)}))${jump}`;
  return (await exec("nvim", ["--server", socket, "--remote-expr", expression])).code === 0;
}

function vimString(text) {
  return `'${text.replaceAll("'", "''")}'`;
}
