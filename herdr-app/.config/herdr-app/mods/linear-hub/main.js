// The Linear mod: the hub as an overlay (⌘L), or, opened as a pane with `{ context: true }`,
// the issue and pull request of the branch its tab is on.
//
// One of two screens runs; this file only picks which. The app hands a mod its props through
// props(), which a mod loaded only to be checked doesn't have.

import { View } from "gpui-kit";
import { props } from "herdr";
import { Hub } from "./hub.js";
import { ContextPane } from "./pane.js";

export default class Linear extends View {
  init(_props, cx) {
    this.screen = props()?.context ? new ContextPane() : new Hub();
    this.screen.init(cx);
  }

  render(cx) {
    return this.screen.render(cx);
  }
}
