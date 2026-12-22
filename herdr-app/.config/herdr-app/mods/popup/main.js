// Ends a popup's terminal with the popup. A click beside a popup, or its close button, takes only
// the window away: the program (Neovim with its language servers, lazygit) ran on unseen.
// Whoever opens a terminal in an overlay puts this mod in a block of no height beside it, with
// props { terminal }.
import { View, div } from "gpui-kit";
import { exec, props } from "herdr";

// "keep" closes the popup too, and the tab it makes is known to hc a moment later. Without an
// answer from the terminal's machine it is left alone.
const END_UNLESS_KEPT = `
sleep 3
terminal=$(hc get "$1" --json) || exit 0
case $terminal in *'"herdr.tab"'*) exit 0 ;; esac
hc kill "$1"`;

export default class Popup extends View {
  init() {
    this.terminal = props()?.terminal;
  }

  render() {
    return div();
  }

  // The app gives close 250 ms, but lets a command it started finish.
  async close() {
    await exec("sh", ["-c", END_UNLESS_KEPT, "sh", this.terminal]);
  }
}
