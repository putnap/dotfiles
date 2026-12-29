// herdr-app's Linear hub (mods/linear-hub) runs here from its own files, unchanged. This gives it Rex where it imports the
// app, and names herdr-app's mods "mods/..." for the files here.
import { plugin } from "bun";

export const MODS = `${import.meta.dir}/../../../../herdr-app/.config/herdr-app/mods`;
const THE_APP = { herdr: "host.js", "gpui-kit": "gpui.js", "gpui-base": "gpui.js" };

plugin({
  name: "herdr-app in Rex",
  setup(build) {
    // Bun before 1.5 asks onResolve for paths only, not for a package's name.
    for (const [name, file] of Object.entries(THE_APP)) build.module(name, async () => ({ exports: await import(`./${file}`), loader: "object" }));
    build.onResolve({ filter: /^mods\// }, ({ path }) => ({ path: Bun.resolveSync(`${MODS}/${path.slice("mods/".length)}`, import.meta.dir) }));
  },
});
