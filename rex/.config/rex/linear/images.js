// An issue's images, saved on this computer by the hub, as pictures the terminal takes: it knows PNG alone.
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";

// Larger than any pane shows it.
const LONGEST_SIDE = 1600;

const known = new Map(); // path -> { png, width, height }, null for one that can't be read

export function imageSize(path) {
  if (!known.has(path)) known.set(path, read(path));
  return known.get(path);
}

// shown: how many of its rows are in view, from the top.
export function imagePicture(path, { png, width, height }, { column, row, columns, rows, shown }) {
  const part = shown < rows ? `w=${width},h=${Math.round((height * shown) / rows)}` : "";
  return { name: `image ${path}`, column, row, columns, rows: shown, part, layer: 0, data: () => ({ about: "f=100", bytes: readFileSync(png) }) };
}

function read(path) {
  const png = `${path}.small.png`;
  try {
    if (!existsSync(png)) execFileSync("sips", ["-s", "format", "png", "-Z", String(LONGEST_SIDE), path, "--out", png], { stdio: "ignore" });
    const header = readFileSync(png).subarray(16, 24);
    return { png, width: header.readUInt32BE(0), height: header.readUInt32BE(4) };
  } catch {
    return null;
  }
}
