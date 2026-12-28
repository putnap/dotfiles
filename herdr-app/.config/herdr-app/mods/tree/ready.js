// Claude desktop's "Ready for review", kept until you are through with a chat. Herdr's own "done"
// turns "idle" the moment you look, even passing through; here a chat that stopped working stays
// ready until you have looked at it a few seconds and moved on, it works again (you replied), its
// pull request merges or closes while it waits, or you click its check.
import { shared, setShared } from "herdr";

const STORE = "tree.ready";
// Looked at this long, a chat left counts as reviewed; a shorter look was passing through.
const REVIEWED_AFTER_MS = 3 * 1000;
const FINISHED_PULL_REQUESTS = ["merged", "closed"];

// { address: { ready, lookedSince, pullRequest } } for the running Claudes not working, kept across restarts.
export function savedReady() {
  return shared(STORE) ?? {};
}

// Whether a running Claude is ready for review: as saved, else as Herdr says until then.
export function isReady(entry, status) {
  return entry ? entry.ready : status === "done";
}

export function dismissReady(address) {
  saveReady({ ...savedReady(), [address]: { ready: false, lookedSince: null } });
}

// Brings the saved state up to now. running: { address: { status, pullRequest } } for every running
// Claude; before: their statuses at the last call (null on the first); here: the focused one's address.
export function followReady(running, before, here, now) {
  const saved = savedReady();
  const next = {};
  for (const [address, chat] of Object.entries(running)) {
    const entry = nextEntry(saved[address], chat, before?.[address], address === here, now);
    if (entry) next[address] = entry;
  }
  if (JSON.stringify(next) !== JSON.stringify(saved)) saveReady(next);
}

// A working chat has no entry; one that just stopped is ready, noting its pull request's state then;
// one looked at notes since when.
function nextEntry(entry, chat, statusBefore, looking, now) {
  if (chat.status === "working") return null;
  const current = statusBefore === "working" ? { ready: true, lookedSince: null, pullRequest: chat.pullRequest } : entry ?? { ready: chat.status === "done", lookedSince: null, pullRequest: chat.pullRequest };
  const next = { ...current, lookedSince: looking ? current.lookedSince ?? now : null };
  return settles(current, chat, looking, now) ? { ...next, ready: false } : next;
}

// A pull request already finished when the chat stopped (more work after the merge) doesn't settle it.
function settles(entry, chat, looking, now) {
  const reviewed = !looking && typeof entry.lookedSince === "number" && now - entry.lookedSince >= REVIEWED_AFTER_MS;
  const finishedSince = FINISHED_PULL_REQUESTS.includes(chat.pullRequest) && !FINISHED_PULL_REQUESTS.includes(entry.pullRequest);
  return entry.ready && (finishedSince || reviewed);
}

function saveReady(ready) {
  setShared(STORE, ready);
}
