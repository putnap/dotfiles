#!/usr/bin/env bash
# The Linear mod (mods/linear) draws what you'd type (identifiers, branches, keys) in the
# terminals' font, the one settings() reports as font_family, and in JetBrains Mono, which
# ships with Herdr, when none is set. Node runs its look with "herdr" and gpui stubbed.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
mod=$dotfiles/herdr-app/.config/herdr-app/mods/linear
scratch=$(mktemp -d /tmp/herdr-app-linear-mono.XXXXXX)
trap 'rm -rf "$scratch"' EXIT

cat > "$scratch/gpui.mjs" <<'STUB'
const element = new Proxy(function () {}, { get: () => element, apply: () => element });
export const div = element, svg = element, h_flex = element;
STUB

cat > "$scratch/herdr.mjs" <<'STUB'
export const settings = () => globalThis.settings;
STUB

cat > "$scratch/test.mjs" <<TEST
import { registerHooks } from "node:module";
const stubs = { herdr: "herdr.mjs", "gpui-kit": "gpui.mjs", "gpui-base": "gpui.mjs" };
registerHooks({
  resolve: (specifier, context, next) => specifier in stubs ? { url: \`file://$scratch/\${stubs[specifier]}\`, shortCircuit: true } : next(specifier, context),
});
const fail = (message) => { console.error("FAIL:", message); process.exit(1); };
const { mono } = await import("$mod/look.js");

globalThis.settings = { font_family: "Berkeley Mono" };
if (mono() !== "Berkeley Mono") fail(\`with a terminal font set: \${mono()}\`);
globalThis.settings = {};
if (mono() !== "JetBrains Mono") fail(\`with none set: \${mono()}\`);
console.log("ok: Linear's mono text follows the terminals' font");
TEST

node "$scratch/test.mjs"
