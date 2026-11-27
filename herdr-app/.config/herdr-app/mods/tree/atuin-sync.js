// Atuin sync, checked on this Mac and every machine herdr reaches: each one's agent threads must
// be captured there and reach this Mac. A machine whose key lives in memory (a symlink, see
// scripts/atuin-memory-key.sh) gets it back from this Mac after a reboot. Problems stay on a red
// shelf and each new one is a toast, so a sync that stopped can't go unnoticed.
import { div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, hc, machines, notify } from "herdr";

// What a machine had this long ago must be captured, and on this Mac, by now.
const BEHIND_MS = 60 * 60 * 1000;

export const PROBE = String.raw`
info=$(atuin info 2>/dev/null)
key=$(printf '%s\n' "$info" | sed -n 's/^key path: //p')
host=$(printf '%s\n' "$info" | sed -n 's/^host id: //p')
echo "host=$host"
echo "key_path=$key"
if [ -L "$key" ]; then echo "key_target=$(readlink "$key")"; fi
if [ -L "$key" ] && [ ! -e "$key" ]; then echo "key=missing"; elif [ -L "$key" ]; then echo "key=memory"; elif [ -f "$key" ]; then echo "key=file"; else echo "key=none"; fi
if [ -e "$key" ]; then echo "key_sum=$({ sha256sum || shasum -a 256; } < "$key" 2>/dev/null | cut -c1-64)"; fi
if atuin status >/dev/null 2>&1; then echo "logged_in=1"; fi
newest=$(ls -t "$HOME"/.claude/projects/*/*.jsonl 2>/dev/null | head -1)
if [ -n "$newest" ]; then echo "transcript_at=$(tail -n 500 "$newest" | grep -o '"timestamp":"[^"]*"' | tail -1 | cut -d '"' -f 4)"; fi
# Its own newest thread: a logged-in machine also holds every other machine's. printf, as dash's
# echo turns the JSON's \n into line breaks.
printf 'thread=%s\n' "$(atuin threads list --style ndjson 2>/dev/null | grep -m 1 "\"host\":\"$host\"")"
`;

// Writes this Mac's key file where the machine's key symlink points, over the machine's ssh.
const RESTORE = String.raw`ssh -o BatchMode=yes "$1" "umask 077; mkdir -p \"\$(dirname '$2')\"; cat > '$2'" < "$3"`;
// The daemon restarts, as it may have started without a key; the threads of the gap come from the transcripts.
const BACKFILL = "atuin daemon restart >/dev/null 2>&1; atuin threads import >/dev/null 2>&1; atuin sync >/dev/null 2>&1";

/** One round: restores missing keys, then returns each problem: a key that stays the same while it
 *  lasts, and its line ("devbox: …"). `seen` keeps what earlier rounds saw; the caller holds it. */
export async function checkAtuinSync(seen) {
  try {
    return await checkEveryMachine(seen);
  } catch (error) {
    return [problem("this Mac", "check", `the sync check itself failed: ${error?.message ?? error}`)];
  }
}

async function checkEveryMachine(seen) {
  const here = await probe(null);
  if (!here.host) return [problem("this Mac", "atuin", "atuin doesn't answer (atuin info)")];
  const reached = await threadTimesByHost();
  const remotes = await remoteMachines();
  const problems = problemsOf("this Mac", here, here, reached, seen);
  for (const machine of remotes) problems.push(...await checkMachine(machine, here, reached, seen));
  return problems;
}

/** The problems that weren't there last round are toasts; the end of all of them is one more. */
export function announce(before, now) {
  const known = new Set(before.map((p) => p.key));
  for (const p of now.filter((p) => !known.has(p.key))) notify({ title: "Atuin sync is broken", body: p.text, level: "error" });
  if (before.length > 0 && now.length === 0) notify({ title: "Atuin sync works again", level: "success" });
}

export function atuinSyncShelf(t, problems) {
  return v_flex().flex_none().border_t(1).border_color(t.border).px(16).py(8).gap(2)
    .child(h_flex().child(div().text_size(12).font_medium().text_color(t.blocked).child("Atuin sync is broken")))
    .children(problems.map((p) => div().text_size(11.5).text_color(t.blocked).child(p.text)));
}

/** What a machine's threads need, in the order a person fixes them. */
export function problemsOf(name, report, here, reached, seen, now = Date.now()) {
  if (!report.host) return [problem(name, "atuin", "atuin doesn't answer (atuin info)")];
  if (report.key === "missing") return [problem(name, "key", "its key is gone from memory and couldn't be put back")];
  if (report.key === "none") return [problem(name, "key", "atuin has no key")];
  if (report.keySum !== here.keySum) return [problem(name, "key", "its atuin key isn't this account's")];
  if (!report.loggedIn) return [problem(name, "login", "atuin isn't logged in")];
  const problems = [];
  const threadAt = report.threadAt ?? 0;
  const messageDue = hadAnHourAgo(seen, `${name}:capture`, report.transcriptAt ?? 0, now);
  if (threadAt < messageDue) {
    problems.push(problem(name, "capture", `its agents' messages from ${age(messageDue, now)} ago aren't captured`));
  }
  const threadDue = report.host === here.host ? 0 : hadAnHourAgo(seen, `${name}:sync`, threadAt, now);
  if ((reached.get(report.host) ?? 0) < threadDue) {
    problems.push(problem(name, "sync", `its threads from ${age(threadDue, now)} ago haven't reached this Mac`));
  }
  return problems;
}

// The newest time a machine reported BEHIND_MS ago or earlier (0 before an hour of rounds), so a
// machine back from a quiet night, or an agent writing right now, is a sync in flight.
function hadAnHourAgo(seen, key, at, now) {
  const rounds = [...(seen.get(key) ?? []), { round: now, at }];
  const old = rounds.filter((r) => now - r.round >= BEHIND_MS);
  seen.set(key, [...old.slice(-1), ...rounds.filter((r) => now - r.round < BEHIND_MS)]);
  return old.at(-1)?.at ?? 0;
}

async function checkMachine(machine, here, reached, seen) {
  let report = await probe(machine.name);
  if (report.unreachable) return []; // herdr shows a machine it can't reach
  if (report.key === "missing" && machine.ssh) {
    await restoreKey(machine, report, here);
    report = await probe(machine.name);
  }
  return problemsOf(machine.name, report, here, reached, seen);
}

async function restoreKey(machine, report, here) {
  const result = await exec("sh", ["-c", RESTORE, "sh", machine.ssh, report.keyTarget, here.keyPath]);
  if (result.code !== 0) return;
  await exec("sh", ["-lc", BACKFILL], { on: machine.name, timeout: 600000 });
  notify({ title: "Atuin key restored", body: `${machine.name} has its atuin key in memory again.`, level: "info" });
}

async function probe(on) {
  let result;
  try {
    result = await exec("sh", ["-lc", PROBE], { on });
  } catch {
    return { unreachable: true };
  }
  return parseProbe(result.stdout);
}

export function parseProbe(stdout) {
  const fields = Object.fromEntries(stdout.split("\n").map((line) => line.split(/=(.*)/s)).filter((pair) => pair.length > 1));
  const thread = fields.thread ? JSON.parse(fields.thread) : null;
  return {
    host: fields.host || null,
    keyPath: fields.key_path || null,
    keyTarget: fields.key_target || null,
    key: fields.key,
    keySum: fields.key_sum || null,
    loggedIn: fields.logged_in === "1",
    transcriptAt: fields.transcript_at ? Date.parse(fields.transcript_at) : null,
    threadAt: thread ? Date.parse(thread.updated_at) : null,
  };
}

// The newest thread of each host that this Mac's atuin has, synced or its own.
async function threadTimesByHost() {
  const result = await exec("sh", ["-lc", "atuin threads list --style ndjson"]);
  const newest = new Map();
  for (const line of result.stdout.split("\n").filter(Boolean)) {
    const thread = JSON.parse(line);
    newest.set(thread.host, Math.max(newest.get(thread.host) ?? 0, Date.parse(thread.updated_at)));
  }
  return newest;
}

// Machines over plain ssh carry the ssh destination a key can be restored over; others carry none.
export async function remoteMachines() {
  const listed = JSON.parse((await hc(["machine", "ls", "--json"])).stdout).machines;
  const names = new Set(machines().map((m) => m.name).filter(Boolean));
  return listed.filter((m) => names.has(m.name)).map((m) => ({ name: m.name, ssh: m.via ? null : m.target }));
}

function problem(name, kind, text) {
  return { key: `${name}:${kind}`, text: `${name}: ${text}` };
}

function age(at, now) {
  const hours = Math.floor((now - at) / 3600000);
  if (hours >= 48) return `${Math.floor(hours / 24)} days`;
  return hours === 1 ? "1 hour" : `${hours} hours`;
}
