// Atuin sync, checked on this Mac and every machine herdr reaches: each one's agent threads must
// be captured there and reach this Mac. A machine whose key lives in memory (a symlink, see
// scripts/atuin-memory-key.sh) gets it back from this Mac after a reboot. Problems stay on a red
// shelf and each new one is a toast, so a sync that stopped can't go unnoticed.
import { div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, hc, machines, notify } from "herdr";

// A session's last message time in atuin, by its id: atuin files a thread under whichever machine it
// saw first, so a host's newest thread says nothing about one machine's sessions.
const THREAD_AT = String.raw`thread_at() { atuin threads show "$1" --style ndjson 2>/dev/null | head -n 1 | grep -o '"updated_at":"[^"]*"' | cut -d '"' -f 4; }`;

// Sessions quiet this long are captured whole on their machine and synced to this Mac (both take
// seconds; atuin syncs every 5 minutes), so any difference is a broken pipe, not one in flight.
const QUIET_MINUTES = 30;
const SLACK_MS = 60 * 1000;

// A transcript's last message time. Claude Code's own bookkeeping lines (an api-request, a
// queue-operation) carry timestamps too, but atuin captures only these four kinds.
const LAST_MESSAGE_AT = String.raw`last_message_at() { tail -n 500 "$1" | grep -E '"type":"(user|assistant|attachment|system)"' | grep -o '"timestamp":"[^"]*"' | tail -1 | cut -d '"' -f 4; }`;

export const PROBE = THREAD_AT + "\n" + LAST_MESSAGE_AT + String.raw`
info=$(atuin info 2>/dev/null)
key=$(printf '%s\n' "$info" | sed -n 's/^key path: //p')
host=$(printf '%s\n' "$info" | sed -n 's/^host id: //p')
echo "host=$host"
echo "key_path=$key"
if [ -L "$key" ]; then echo "key_target=$(readlink "$key")"; fi
if [ -L "$key" ] && [ ! -e "$key" ]; then echo "key=missing"; elif [ -L "$key" ]; then echo "key=memory"; elif [ -f "$key" ]; then echo "key=file"; else echo "key=none"; fi
if [ -e "$key" ]; then echo "key_sum=$({ sha256sum || shasum -a 256; } < "$key" 2>/dev/null | cut -c1-64)"; fi
if atuin status >/dev/null 2>&1; then echo "logged_in=1"; fi
# Right after its daemon starts atuin fails every lookup, which would read as no session being captured.
atuin threads show latest >/dev/null 2>&1 || exit 0
# Each session of the last day quiet for ${QUIET_MINUTES} minutes: its id, its transcript's last message, atuin's.
find "$HOME"/.claude/projects -mindepth 2 -maxdepth 2 -name '*.jsonl' -mmin -1440 -mmin +${QUIET_MINUTES} -exec ls -t {} + 2>/dev/null | head -n 10 |
  while read -r file; do
    id=$(basename "$file" .jsonl)
    echo "session=$id $(last_message_at "$file") $(thread_at "$id")"
  done
`;

// The same sessions as this Mac's atuin has them: a machine's threads reach here through the account.
const ON_THIS_MAC = THREAD_AT + String.raw`
for id; do echo "$id $(thread_at "$id")"; done`;

// Writes this Mac's key file where the machine's key symlink points, over the machine's ssh.
const RESTORE = String.raw`ssh -o BatchMode=yes "$1" "umask 077; mkdir -p \"\$(dirname '$2')\"; cat > '$2'" < "$3"`;
// The daemon restarts, as it may have started without a key; the threads of the gap come from the transcripts.
const BACKFILL = "atuin daemon restart >/dev/null 2>&1; atuin threads import >/dev/null 2>&1; atuin sync >/dev/null 2>&1";

/** One round: restores missing keys, then returns each problem: a key that stays the same while it
 *  lasts, and its line ("devbox: …"). Null when the round couldn't finish (atuin busy past exec's
 *  30 s): that says nothing about the sync, so the last answer stands. */
export async function checkAtuinSync() {
  try {
    return await checkEveryMachine();
  } catch {
    return null;
  }
}

async function checkEveryMachine() {
  const here = await probe(null);
  if (!here.host) return [problem("this Mac", "atuin", "atuin doesn't answer (atuin info)")];
  const remotes = await remoteMachines();
  const problems = problemsOf("this Mac", here, here, null);
  for (const machine of remotes) problems.push(...await checkMachine(machine, here));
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

/** What a machine's threads need, in the order a person fixes them. `onThisMac` holds this Mac's
 *  last message time of each of the machine's sessions; null for this Mac itself. */
export function problemsOf(name, report, here, onThisMac, now = Date.now()) {
  if (!report.host) return [problem(name, "atuin", "atuin doesn't answer (atuin info)")];
  if (report.key === "missing") return [problem(name, "key", "its key is gone from memory and couldn't be put back")];
  if (report.key === "none") return [problem(name, "key", "atuin has no key")];
  if (report.keySum !== here.keySum) return [problem(name, "key", "its atuin key isn't this account's")];
  if (!report.loggedIn) return [problem(name, "login", "atuin isn't logged in")];
  const uncaptured = report.sessions.filter((s) => behind(s.threadAt, s.transcriptAt));
  const unsynced = report.sessions.filter((s) => onThisMac !== null && !uncaptured.includes(s) && behind(onThisMac.get(s.id), s.threadAt));
  const problems = [];
  if (uncaptured.length > 0) problems.push(problem(name, "capture", sessions(uncaptured, now, "isn't captured", "aren't captured")));
  if (unsynced.length > 0) problems.push(problem(name, "sync", sessions(unsynced, now, "hasn't reached this Mac", "haven't reached this Mac")));
  return problems;
}

async function checkMachine(machine, here) {
  let report = await probe(machine.name);
  if (report.unreachable) return []; // herdr shows a machine it can't reach
  if (report.key === "missing" && machine.ssh) {
    await restoreKey(machine, report, here);
    report = await probe(machine.name);
  }
  return problemsOf(machine.name, report, here, await threadTimesOnThisMac(report.sessions));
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
  const lines = stdout.split("\n");
  const fields = Object.fromEntries(lines.map((line) => line.split(/=(.*)/s)).filter((pair) => pair.length > 1));
  return {
    host: fields.host || null,
    keyPath: fields.key_path || null,
    keyTarget: fields.key_target || null,
    key: fields.key,
    keySum: fields.key_sum || null,
    loggedIn: fields.logged_in === "1",
    // A transcript without a message yet has nothing to capture.
    sessions: lines.filter((line) => line.startsWith("session=")).map(parseSession).filter((s) => !Number.isNaN(s.transcriptAt)),
  };
}

// "session=<id> <transcript's last message> <atuin's last message>", the last empty when atuin lacks it.
function parseSession(line) {
  const [id, transcriptAt, threadAt] = line.slice("session=".length).split(" ");
  return { id, transcriptAt: Date.parse(transcriptAt), threadAt: threadAt ? Date.parse(threadAt) : null };
}

async function threadTimesOnThisMac(sessions) {
  if (sessions.length === 0) return new Map();
  const result = await exec("sh", ["-lc", ON_THIS_MAC, "sh", ...sessions.map((s) => s.id)]);
  const pairs = result.stdout.split("\n").filter(Boolean).map((line) => line.split(" "));
  return new Map(pairs.filter(([, at]) => at).map(([id, at]) => [id, Date.parse(at)]));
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

// A copy is behind when it lacks the session or misses its last minute.
function behind(copyAt, at) {
  return copyAt == null || copyAt < at - SLACK_MS;
}

// "its session from 2 hours ago isn't captured", "its 3 sessions since 5 hours ago aren't captured".
function sessions(list, now, one, many) {
  const oldest = age(Math.min(...list.map((s) => s.transcriptAt)), now);
  return list.length === 1 ? `its session from ${oldest} ago ${one}` : `its ${list.length} sessions since ${oldest} ago ${many}`;
}

function age(at, now) {
  const hours = Math.floor((now - at) / 3600000);
  if (hours === 0) return `${Math.floor((now - at) / 60000)} minutes`;
  return hours === 1 ? "1 hour" : `${hours} hours`;
}
