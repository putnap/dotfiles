// The bottom line as vim's command line: one input that is asked for a search, a command or a
// comment, and shows `idleText` (the kept filter) when it is asked for nothing.

import { InputState } from "gpui-base";

export class Prompt {
  // `kinds` is name -> { label, sign, typed(text), entered(text, cx), cancelled() }, the last
  // three as needed. `release` gives the keyboard back to the list; `changed` is told after
  // the line did something on its own (typing, Enter, a click).
  constructor(kinds, idleText, release, changed) {
    this.kinds = kinds;
    this.idleText = idleText;
    this.release = release;
    this.changed = changed;
    this.name = null; // what is being asked for, null when nothing is
    this.input = InputState.new({ placeholder: "" });
    this.input.on("change", (_e, cx) => this.type(this.input.value(), cx));
    this.input.on("submit", (_e, cx) => this.enter(cx));
    this.input.on("focus", (_e, cx) => this.clicked(cx));
    this.input.on("blur", (_e, cx) => this.left(cx));
  }

  kind() {
    return this.name ? this.kinds[this.name] : null;
  }

  // Focused a tick later, so the key that asked isn't typed into the line.
  ask(name, text, cx) {
    this.name = name;
    this.input.set_value(text);
    cx.timer.after(0, () => this.input.focus());
  }

  type(text, cx) {
    this.kind()?.typed?.(text);
    this.changed(cx);
  }

  enter(cx) {
    const kind = this.kind();
    if (!kind) return;
    const text = this.input.value().trim();
    this.close();
    kind.entered(text, cx);
    this.changed(cx);
  }

  cancel() {
    this.kind()?.cancelled?.();
    this.close();
  }

  close() {
    this.name = null;
    this.rest();
    this.release();
  }

  // What the line shows while nothing is asked.
  rest() {
    if (!this.name) this.input.set_value(this.idleText());
  }

  // A click on the line starts a search.
  clicked(cx) {
    if (!this.name) this.name = "search";
    this.changed(cx);
  }

  // The keyboard went elsewhere while the line was being typed in.
  left(cx) {
    if (this.name) this.close();
    this.changed(cx);
  }
}
