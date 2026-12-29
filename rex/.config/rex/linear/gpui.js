// What the hub's files import of herdr-app's drawing. draw.js here draws instead, so only what keeps state is real: the
// line that is typed in, and where the list should scroll to.

export const VirtualListScrollHandle = { new: () => new ListScroll() };
export const InputState = { new: () => new Input() };
export class View {}
export const div = null, image = null, svg = null, v_flex = null, h_flex = null, TextView = null, Scrollbar = null, v_virtual_list = null;
export { Input };

class ListScroll {
  constructor() {
    this.top = 0; // the list's first line on screen
    this.wanted = null; // the entry to bring in sight when next drawn
  }

  scroll_to_item(index) {
    this.wanted = index;
  }
}

class Input {
  constructor() {
    this.text = "";
    this.at = 0; // the cursor's place, in characters
    this.focused = false;
    this.handlers = {};
  }

  on(event, handler) {
    this.handlers[event] = handler;
  }

  // Set by main.js: what the handlers get to act on the app with.
  static cx = null;

  tell(event) {
    this.handlers[event]?.(null, Input.cx);
  }

  value() {
    return this.text;
  }

  set_value(text) {
    if (text === this.text) return;
    this.text = text;
    this.at = [...text].length;
  }

  focus() {
    if (this.focused) return;
    this.focused = true;
    this.tell("focus");
  }

  blur() {
    if (!this.focused) return;
    this.focused = false;
    this.tell("blur");
  }

  // A key while it is typed in, as terminal.js tells it.
  key(event) {
    const edit = EDITS[event.keystroke];
    if (edit) this.change(...edit([...this.text], this.at));
    else if (event.key_char) this.type(event.key_char);
  }

  type(text) {
    const characters = [...this.text];
    this.change([...characters.slice(0, this.at), ...text, ...characters.slice(this.at)], this.at + [...text].length);
  }

  change(characters, at) {
    const text = characters.join("");
    const changed = text !== this.text;
    this.text = text;
    this.at = Math.max(0, Math.min(at, characters.length));
    if (changed) this.tell("change");
  }
}

// What a key does to the characters and the cursor's place among them.
const EDITS = {
  backspace: (characters, at) => [characters.toSpliced(Math.max(0, at - 1), Math.min(1, at)), at - 1],
  delete: (characters, at) => [characters.toSpliced(at, 1), at],
  left: (characters, at) => [characters, at - 1],
  right: (characters, at) => [characters, at + 1],
  home: (characters) => [characters, 0],
  end: (characters) => [characters, characters.length],
  "ctrl-a": (characters) => [characters, 0],
  "ctrl-e": (characters) => [characters, characters.length],
  "ctrl-u": (characters, at) => [characters.slice(at), 0],
  "ctrl-w": (characters, at) => withoutWord(characters, at),
};

function withoutWord(characters, at) {
  const kept = characters.slice(0, at).join("").replace(/\S*\s*$/, "");
  return [[...kept, ...characters.slice(at)], [...kept].length];
}
