// An issue read whole: what Linear has of it, with the images its text shows saved on this
// computer. The preview draws them; an agent is handed the issue as a file that names them.

import { writeFile } from "fs/promises";
import { exec, appHome } from "herdr";
import { issue as readIssue } from "./linear.js";
import { saveImages } from "./uploads.js";
import { age } from "./rows.js";

const COMMENT_LIMIT = 10;

// The issue with its description, comments and `images`: [{ url, path }].
export async function readWholeIssue(id) {
  const issue = await readIssue(id);
  const said = [issue.description ?? "", ...issue.comments.nodes.map((c) => c.body)].join("\n");
  return { ...issue, images: await saveImages(said) };
}

// Writes a whole issue as markdown for an agent, its images named by where they were saved;
// resolves with the file's path.
export async function writeIssueContext(issue) {
  const dir = `${appHome()}/linear-hub/context`;
  const path = `${dir}/${issue.identifier}.md`;
  await exec("mkdir", ["-p", dir]);
  await writeFile(path, withLocalImages(issueMarkdown(issue), issue.images));
  return path;
}

export function issueMarkdown(issue) {
  const comments = issue.comments.nodes.slice(-COMMENT_LIMIT);
  const lines = [`# ${issue.identifier}: ${issue.title}`, "", issue.url, `Status: ${issue.state.name}`, "", issue.description ?? "", ""];
  if (comments.length) lines.push("## Comments", "");
  for (const comment of comments) lines.push(`### ${comment.user?.displayName ?? "Linear"}, ${age(comment.createdAt)} ago`, "", comment.body, "");
  return lines.join("\n");
}

// Each image's address swapped for where it was saved.
export function withLocalImages(text, images) {
  return images.reduce((out, image) => out.replaceAll(image.url, image.path), text);
}
