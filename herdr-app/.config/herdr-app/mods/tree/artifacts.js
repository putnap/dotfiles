// Agents' pages (~/artifacts/<project>/, see ~/.claude/CLAUDE.md) made on another machine, copied
// into this Mac's ~/artifacts so they open here. Pulled over ssh: the machines never reach this Mac,
// and nothing on them serves the pages to other people on the box.
import { exec, home, notify } from "herdr";
import { remoteMachines } from "./atuin-sync.js";

// The page a click on the toast opens: the newest one that arrived.
let newestPage = null;

/** Copies what's new in each ssh machine's ~/artifacts; a page this Mac has newer stays. Each
 *  machine's arrivals are one toast, and a click on it opens the page. */
export async function pullArtifacts() {
  const machines = (await remoteMachines().catch(() => [])).filter((m) => m.ssh);
  await Promise.all(machines.map(async (m) => announce(m.name, await pull(m.ssh))));
}

export function openNewestPage() {
  if (newestPage) exec("open", [`${home()}/artifacts/${newestPage}`]);
}

// A machine without ~/artifacts, or out of reach, has nothing to pull this minute.
async function pull(ssh) {
  const copied = await exec("rsync", ["-au", "--out-format=%n", `${ssh}:artifacts/`, `${home()}/artifacts/`], { timeout: 120000 }).catch(() => null);
  return (copied?.stdout ?? "").split("\n").filter((name) => name.endsWith(".html"));
}

function announce(machine, pages) {
  if (pages.length === 0) return;
  newestPage = pages.at(-1);
  const more = pages.length > 1 ? ` and ${pages.length - 1} more` : "";
  notify({ title: `New page from ${machine}`, body: `${newestPage}${more}. Click to open.`, level: "info", action: { name: "tree.open-page" } });
}
