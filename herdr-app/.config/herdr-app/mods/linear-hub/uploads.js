// Linear's uploads (the screenshots in an issue) saved on this computer, where the preview can
// draw them and an agent can open them. They need the sign-in, so their address alone is no use.

import { createHash, randomUUID } from "crypto";
import { writeFile } from "fs/promises";
import { exec, appHome } from "herdr";
import { accessToken } from "./auth.js";

const UPLOAD = /https:\/\/uploads\.linear\.app\/[^\s)"'>\]]+/g;
const LIMIT = 10;
const IMAGE_TYPES = { "image/png": "png", "image/jpeg": "jpg", "image/gif": "gif", "image/webp": "webp" };
// What an upload that isn't an image is kept as, so it isn't fetched again each time.
const NOT_AN_IMAGE = "other";

// The images among the uploads `text` names, each fetched once: [{ url, path }].
export async function saveImages(text) {
  const urls = uploadsIn(text);
  if (urls.length === 0) return [];
  const dir = `${appHome()}/linear-hub/uploads`;
  await exec("sh", ["-c", 'mkdir -p "$1" && chmod 700 "$1"', "sh", dir]);
  const images = [];
  for (const url of urls) {
    const base = `${dir}/${createHash("sha256").update(url).digest("hex").slice(0, 16)}`;
    const path = (await savedAs(base)) ?? (await download(url, base, dir));
    if (path && !path.endsWith(`.${NOT_AN_IMAGE}`)) images.push({ url, path });
  }
  return images;
}

export function uploadsIn(text) {
  return [...new Set(text.match(UPLOAD) ?? [])].slice(0, LIMIT);
}

// The file an upload was saved as, whatever its type; null when it wasn't yet.
async function savedAs(base) {
  const r = await exec("sh", ["-c", 'ls "$1".* 2>/dev/null | head -n 1', "sh", base]);
  return r.stdout.trim() || null;
}

// The file named for what the server said it is; null when it didn't come down. curl reads the
// token from a file of its own in the private folder, never from argv, which any local user can
// read with ps.
async function download(url, base, dir) {
  const header = `${dir}/auth-${randomUUID()}`;
  await writeFile(header, `Authorization: Bearer ${await accessToken()}\n`);
  const r = await exec("curl", ["-fsSL", "--max-time", "20", "-H", `@${header}`, "-o", base, "-w", "%{content_type}", url]);
  await exec("rm", ["-f", header]);
  if (r.code !== 0) return null;
  const path = `${base}.${IMAGE_TYPES[r.stdout.trim().split(";")[0]] ?? NOT_AN_IMAGE}`;
  await exec("mv", [base, path]);
  return path;
}
