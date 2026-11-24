// How far a document scrolls, worked out from what the app measured of it: the height of each
// block and of the pane. A document is scrolled by choosing its first block on screen, so one
// that fits its pane can't be scrolled at all. Pure.
//
// `heights[i]` is block i's height, missing until it was drawn once (then it counts as nothing);
// `pane` is the pane's height, 0 until it was drawn. Nothing scrolls before it was measured.
// `gap` is the space between blocks.

// The furthest a document scrolls: the first block from which the rest fits the pane. 0 when
// all of it fits; the last block when even that one doesn't.
export function lastTop(heights, count, pane, gap) {
  if (pane === 0) return 0;
  let rest = 0;
  for (let top = count - 1; top >= 0; top--) {
    rest += heightOf(heights, top) + (top < count - 1 ? gap : 0);
    if (rest > pane) return Math.min(top + 1, count - 1);
  }
  return 0;
}

// The block that comes first after scrolling `distance` from block `from`: down when positive,
// up when negative, by whole blocks and at least one.
export function topAfter(heights, count, from, distance, gap) {
  const step = Math.sign(distance);
  let top = from;
  let gone = 0;
  do {
    gone += heightOf(heights, step > 0 ? top : top - 1) + gap;
    top += step;
  } while (gone < Math.abs(distance) && top > 0 && top < count - 1);
  return Math.max(0, Math.min(top, count - 1));
}

function heightOf(heights, index) {
  return heights[index] ?? 0;
}
