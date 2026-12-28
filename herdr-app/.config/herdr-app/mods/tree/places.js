// The machines and git repositories a new chat can start in: every repository the sidebar has seen
// open, by its main folder, kept so one no space shows any more is still offered.
import { shared, setShared, machines } from "herdr";

const STORE = "tree.places";

// [{ machine, folder, name }], machine null for this computer: this computer's first, then each
// machine's in the order herdr knows them, each machine's by name.
export function savedPlaces() {
  const order = machines().map((m) => m.name ?? null);
  const rank = (place) => (order.includes(place.machine) ? order.indexOf(place.machine) : order.length);
  return [...(shared(STORE) ?? [])].sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name));
}

// The repositories' names in the order first seen, so a new one never shifts another's colour.
export function repoNames() {
  return [...new Set((shared(STORE) ?? []).map((p) => p.name))];
}

// checkouts: model.js's. Adds each repository's main folder not kept yet.
export function rememberPlaces(checkouts) {
  const saved = shared(STORE) ?? [];
  const found = checkouts.filter((c) => c.repoTop).map((c) => ({ machine: c.machine, folder: c.repoTop, name: c.repo }));
  const fresh = found.filter((place, i) => !saved.some((s) => samePlace(s, place)) && found.findIndex((f) => samePlace(f, place)) === i);
  if (fresh.length > 0) setShared(STORE, [...saved, ...fresh]);
}

// Which of `places` holds `near` ({ machine, folder }): the repository it is in, or a worktree of
// one kept inside it; -1 when none does.
export function placeHolding(places, near) {
  return places.findIndex((p) => p.machine === (near?.machine ?? null) && (near.folder === p.folder || near.folder?.startsWith(`${p.folder}/`)));
}

function samePlace(a, b) {
  return a.machine === b.machine && a.folder === b.folder;
}
