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
  const nvim = nvimInTab(source.tab);
  const path = link.kind === "file" ? filePath(link, source) : null;
  if (!nvim || !path || NOT_TEXT.test(path)) return "pass";
  if (!(await isFile(path, source.machine))) return "pass";
  const opened = await openInNvim(nvim.terminal, path, position(link.raw), source.machine);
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

// Herdr resolves only this machine's paths. Another machine's is the clicked text, without its
// :line:column or the sentence's punctuation, from the folder its terminal is in.
function filePath(link, source) {
  if (!source.machine) return link.path;
  const text = link.raw.replace(/(?::\d+(?:[:-]\d+)?|#L\d+(?:-L?\d+)?)?[.,;:)]*$/, "");
  if (text.startsWith("/")) return text;
  return source.cwd ? `${source.cwd}/${text}` : null;
}

async function isFile(path, machine) {
  return (await exec("test", ["-f", path], { on: machine })).code === 0;
}

// The line and column from a diagnostic suffix: "file.rs:42" or "file.rs:42:7".
function position(raw) {
  const match = raw.match(/:(\d+)(?::(\d+))?\D*$/);
  return { line: Number(match?.[1] ?? 0), column: Number(match?.[2] ?? 1) };
}

// Neovim listens on a socket named after its terminal (nvim/lua/plugins/smart-splits.lua), in the
// home of the machine it runs on.
async function openInNvim(terminal, path, { line, column }, machine) {
  const jump = line > 0 ? ` .. execute('call cursor(${line}, ${column})')` : "";
  const expression = `execute('edit ' .. fnameescape(${vimString(path)}))${jump}`;
  const send = 'exec nvim --server "$HOME/.local/state/nvim/hc/$1.sock" --remote-expr "$2"';
  return (await exec("sh", ["-c", send, "sh", terminal, expression], { on: machine })).code === 0;
}

function vimString(text) {
  return `'${text.replaceAll("'", "''")}'`;
}
