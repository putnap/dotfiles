// What the agent started in a worktree runs: the program, and the first thing it is told.

import { notify } from "herdr";
import { readWholeIssue, writeIssueContext } from "./context.js";

const AGENT = ["claude"];
// The agent of the Linear workspace that works on the server (the repo's Hub triggers).
export const HUB_AGENT = "pickitoobot";
// What a new agent is told first: it is there to talk, and starts nothing by itself.
const WORK_TOGETHER = "Work on these Linear issues together, in this one worktree:";
const TALK_IT_OVER = "I want to talk this over. Read it, then wait for what I ask: change nothing and review nothing yet.";

// One agent on the issues: alone, the issue's own task; together, each issue's lines.
export async function issuesArgv(issues, machine) {
  if (issues.length === 1) return issueArgv(issues[0], machine);
  const rows = issues.map((issue) => ({ issue }));
  return [...AGENT, [WORK_TOGETHER, ...(await linesAbout(rows, Boolean(machine)))].join("\n\n")];
}

// An agent on an issue. On this computer it is also pointed at the issue's description,
// comments and images, saved as files; a remote one gets the link alone.
async function issueArgv(issue, machine) {
  const task = `Work on the Linear issue ${issue.identifier}: ${issue.url}`;
  if (machine) return [...AGENT, task];
  const context = await savedContext(issue);
  return [...AGENT, context ? `${task}\nIts description and comments are saved in ${context}, which names its images as files.` : task];
}

// What an agent is told to do about a pull request's review: the threads are GitHub's to
// list, and what the hub already knows of the bots' findings saves it the reading.
export function fixReviewPrompt(pr) {
  const findings = pr.botFindings.map((finding) => `- ${finding.path}: ${finding.text}`);
  const known = findings.length ? ["", "The bots' findings nobody has answered:", ...findings] : [];
  return [`Go through the unresolved review threads on ${pr.url} (gh lists them). Fix what is valid, and answer on the thread where it isn't.`, ...known].join("\n");
}

export function fixReviewArgv(pr) {
  return [...AGENT, fixReviewPrompt(pr)];
}

// What an agent already at work is told about the chosen rows: your words, then each issue
// (with its saved context when the agent is on this computer) or pull request.
export async function messageAbout(words, rows, terminal) {
  const remote = terminal.includes("/"); // another machine's terminals are named machine/t7
  return [words || "Take a look at this.", ...(await linesAbout(rows, remote))].join("\n\n");
}

// A new agent to talk the chosen rows over with: told what they are, and to wait for you.
export async function talkArgv(rows, machine) {
  return [...AGENT, [TALK_IT_OVER, ...(await linesAbout(rows, Boolean(machine)))].join("\n\n")];
}

async function linesAbout(rows, remote) {
  const about = [];
  for (const row of rows) about.push(row.issue ? await issueLines(row.issue, remote) : pullRequestLines(row.pullRequest));
  return about;
}

async function issueLines(issue, remote) {
  const context = remote ? null : await savedContext(issue);
  const lines = [`Linear issue ${issue.identifier}: ${issue.title}`, issue.url];
  if (context) lines.push(`Its description and comments are saved in ${context}, which names its images as files.`);
  return lines.join("\n");
}

function pullRequestLines(pr) {
  return [`Pull request #${pr.number}: ${pr.title}`, pr.url, `Linear's review of it: ${pr.reviewUrl}`].join("\n");
}

// The context file's path; null, with a toast saying why, when it couldn't be written. The
// agent still starts: the link is enough to work from.
async function savedContext(issue) {
  try {
    return await writeIssueContext(await readWholeIssue(issue.id));
  } catch (e) {
    notify({ title: "Linear", body: `${issue.identifier} starts without its saved context: ${e.message ?? e}` });
    return null;
  }
}
