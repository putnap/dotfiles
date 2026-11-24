// Ctrl/Cmd-click on a file path (src/app.rs:42:7) opens it in the Neovim already running in the
// same tab, at that line and column, and focuses its pane. With no Neovim there, Herdr opens it.
import { exec, home, panes, run } from "herdr";

// Neovim can't show these; the usual opener can.
const NOT_TEXT = /\.(png|jpe?g|gif|webp|pdf|ico|zip|gz)$/i;

/** @type {import("herdr").HandleLink} */
export async function handleLink({ link, source }) {
  if (link.kind !== "file" || !link.path || NOT_TEXT.test(link.path)) return "pass";
  const nvim = nvimInTab(source.tab);
  if (!nvim || !(await isFile(link.path))) return "pass";
  const opened = await openInNvim(nvim.terminal, link.path, position(link.raw));
  if (!opened) return "pass";
  run("pane.focus", { pane: nvim.pane });
  return "handled";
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
