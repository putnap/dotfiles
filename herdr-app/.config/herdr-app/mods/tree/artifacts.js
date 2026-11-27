// Agents' pages (~/artifacts/<project>/, see ~/.claude/CLAUDE.md) made on another machine, copied
// into this Mac's ~/artifacts so they open here. Pulled over ssh: the machines never reach this Mac,
// and nothing on them serves the pages to other people on the box.
import { exec, home } from "herdr";
import { remoteMachines } from "./atuin-sync.js";

/** Copies what's new in each ssh machine's ~/artifacts; a page this Mac has newer stays. */
export async function pullArtifacts() {
  const machines = (await remoteMachines().catch(() => [])).filter((m) => m.ssh);
  await Promise.all(machines.map((m) => pull(m.ssh)));
}

// A machine without ~/artifacts, or out of reach, has nothing to pull this minute.
function pull(ssh) {
  return exec("rsync", ["-au", `${ssh}:artifacts/`, `${home()}/artifacts/`], { timeout: 120000 }).catch(() => null);
}
