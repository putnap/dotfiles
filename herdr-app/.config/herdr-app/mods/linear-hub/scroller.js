// Where a document is scrolled to, and what the app measured of it (scroll.js works out the
// rest). The hub's preview and the context pane each keep one.

import { lastTop, topAfter } from "./scroll.js";

// The space between a document's blocks, which scrolling counts with their heights.
export const BLOCK_GAP = 10;

export class Scroller {
  constructor() {
    this.top = 0; // the document's first block on screen
    this.pane = 0; // the pane's height, and each block's, as the app measured them
    this.heights = [];
  }

  // A new document: from its top, nothing measured yet.
  reset() {
    this.top = 0;
    this.heights = [];
  }

  // The furthest a document of `count` blocks scrolls: where the rest of it fits the pane.
  last(count) {
    return lastTop(this.heights, count, this.pane, BLOCK_GAP);
  }

  to(index, count) {
    this.top = Math.max(0, Math.min(index, this.last(count)));
  }

  // By a share of the pane's height. A document that fits its pane doesn't scroll.
  byPanes(share, count) {
    this.to(topAfter(this.heights, count, this.top, share * this.pane, BLOCK_GAP), count);
  }

  // What drawing a document needs (draw.documentView): where it starts and where the app's
  // measurements go. A measurement that changed what fits draws again.
  view(count) {
    const from = Math.min(this.top, this.last(count));
    return { from, measurePane: (height, cx) => this.measurePane(height, cx), measureBlock: (index, height, cx) => this.measureBlock(index, height, cx) };
  }

  measurePane(height, cx) {
    if (Math.abs(height - this.pane) < 1) return;
    this.pane = height;
    cx.notify();
  }

  measureBlock(index, height, cx) {
    if (Math.abs(height - (this.heights[index] ?? 0)) < 1) return;
    this.heights[index] = height;
    cx.notify();
  }
}
