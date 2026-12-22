#!/usr/bin/env bash
# herdr-app's popup mod (mods/popup): dismissing a popup ends its terminal, unless "keep" made it
# a tab or its machine doesn't answer.
# Runs the mod in node with "herdr" and the gpui modules stubbed, and hc and sleep faked on PATH.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-popup.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

mkdir "$scratch/bin"
printf '#!/bin/sh\n' > "$scratch/bin/sleep"
cat > "$scratch/bin/hc" <<'STUB'
#!/bin/sh
case "$1 $2" in
  "get dismissed") echo '{"address":"dismissed","labels":{}}' ;;
  "get kept") echo '{"address":"kept","labels":{"herdr.tab":"tb1"}}' ;;
  "get unreachable") exit 1 ;;
  kill*) echo "$2" >> "$KILLED" ;;
esac
STUB
chmod +x "$scratch/bin/"*

cat > "$scratch/gpui.mjs" <<'STUB'
export class View {}
export const div = () => null;
STUB
cat > "$scratch/herdr.mjs" <<'STUB'
import { spawnSync } from "node:child_process";
export const props = () => globalThis.popupProps;
export const exec = async (command, args) => { spawnSync(command, args); };
STUB
cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
import { existsSync, readFileSync } from "node:fs";
import assert from "node:assert/strict";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs" };
registerHooks({ resolve: (s, c, n) => stubs[s] ? { url: "file://$scratch/" + stubs[s], shortCircuit: true } : n(s, c) });
const { default: Popup } = await import("$dotfiles/herdr-app/.config/herdr-app/mods/popup/main.js");

async function killedAfterDismissing(terminal) {
  globalThis.popupProps = { terminal };
  const popup = new Popup();
  popup.init();
  await popup.close();
  return existsSync(process.env.KILLED) ? readFileSync(process.env.KILLED, "utf8") : "";
}
assert.equal(await killedAfterDismissing("kept"), "", "a kept terminal runs on in its tab");
assert.equal(await killedAfterDismissing("unreachable"), "", "one whose machine doesn't answer is left alone");
assert.equal(await killedAfterDismissing("dismissed"), "dismissed\\n", "a dismissed popup's terminal ends");
console.log("ok herdr-app popup");
TEST
KILLED=$scratch/killed PATH="$scratch/bin:$PATH" node "$scratch/test.mjs"
