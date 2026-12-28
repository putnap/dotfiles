// The Reviews shelf: the pull requests waiting on your review and your own open ones, asked of
// GitHub and kept to those Linear follows (it comments on them), as Linear's Reviews page is.
// One row, shown only while there is something to say; a click opens the Linear hub on its
// Reviews tab. What changed since the last answer is said as a toast.
import { div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, openOverlay, readTextFile, appHome } from "herdr";
import { openReview } from "./git.js";

const HUB = "linear-hub";
const LINEAR = "linear-code";
const PULL_REQUESTS = `nodes { ... on PullRequest {
  number title url reviewDecision
  comments(first: 5) { nodes { author { login } } }
  commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
} }`;
const QUERY = `query {
  waiting: search(query: "is:pr is:open review-requested:@me", type: ISSUE, first: 50) { ${PULL_REQUESTS} }
  mine: search(query: "is:pr is:open author:@me", type: ISSUE, first: 50) { ${PULL_REQUESTS} }
}`;
const FAILING = new Set(["FAILURE", "ERROR"]);

// { waiting, mine }: pull requests as { number, title, url, failing, approved }. Null when
// GitHub can't be asked, so a blip isn't taken for everything having gone away.
export async function askReviews() {
  const r = await exec("gh", ["api", "graphql", "-f", `query=${QUERY}`]);
  if (r.code !== 0) return null;
  const found = JSON.parse(r.stdout).data;
  return { waiting: followed(found.waiting.nodes), mine: followed(found.mine.nodes) };
}

// What is new in `after` that is worth a toast: a review asked of you, your own pull request's
// checks turning red, or its approval. [{ title, body, level }]
export function reviewEvents(before, after) {
  const asked = after.waiting.filter((pr) => !has(before.waiting, pr)).map((pr) => event("Review requested", pr, "info"));
  const red = after.mine.filter((pr) => pr.failing && !was(before.mine, pr, "failing")).map((pr) => event("Checks failing", pr, "error"));
  const approved = after.mine.filter((pr) => pr.approved && !was(before.mine, pr, "approved")).map((pr) => event("Approved", pr, "success"));
  return [...asked, ...red, ...approved];
}

export function hasReviews(reviews) {
  return reviews.waiting.length > 0 || failingCount(reviews) > 0;
}

export function reviewsShelf(t, reviews) {
  const failing = failingCount(reviews);
  return h_flex().id("tree-reviews").h(32).flex_none().px(16).gap(8).items_center().border_t(1).border_color(t.border)
    .cursor_pointer().hover((s) => s.bg(t.hover))
    .on_click((_e, cx) => cx.spawn(openReviews))
    .child(svg("mods/tree/git-pull-request.svg").size(12).text_color(t.dim))
    .child(div().flex_1().text_size(12).font_medium().text_color(t.dim).child("Reviews"))
    .when(failing > 0, (el) => el.child(div().text_size(11.5).text_color(t.blocked).child(`${failing} failing`)))
    .when(reviews.waiting.length > 0, (el) => el.child(div().text_size(11.5).text_color(t.foreground).child(`${reviews.waiting.length} to review`)));
}

// Your open pull requests no project claims (pullRequestsInNoProject), folded to a count; open,
// each opens on GitHub.
export function noProjectShelf(t, pullRequests, open, toggle) {
  return v_flex().flex_none().border_t(1).border_color(t.border)
    .child(h_flex().id("tree-no-project-prs").h(32).flex_none().px(16).gap(8).items_center().cursor_pointer().hover((s) => s.bg(t.hover))
      .on_click(toggle)
      .child(svg("mods/tree/git-pull-request.svg").size(12).text_color(t.dim))
      .child(div().flex_1().text_size(12).font_medium().text_color(t.dim).child("Pull requests in no project"))
      .child(div().text_size(11.5).text_color(t.foreground).child(String(pullRequests.length)))
      .child(svg(`mods/workspace-chrome/${open ? "chevron-down" : "chevron-right"}.svg`).size(12).text_color(t.dim)))
    .when(open, (el) => el.children(pullRequests.map((pr) => h_flex().id(`tree-no-project-pr-${pr.number}`).h(26).flex_none().px(16).gap(8)
      .items_center().cursor_pointer().hover((s) => s.bg(t.hover)).on_click((_e, cx) => openReview(cx, null, pr))
      .child(div().flex_none().text_size(11.5).text_color(t.dim).child(`#${pr.number}`))
      .child(div().flex_1().min_w(0).truncate().text_size(12).text_color(t.foreground).child(pr.title)))));
}

// Mods can't share files, so the hub is opened as its own mod.json says, on the tab asked for.
export async function openReviews() {
  const mod = JSON.parse(await readTextFile(`${appHome()}/mods/${HUB}/mod.json`));
  openOverlay({ mod: HUB, ...mod.overlay, props: { tab: "reviews" } });
}

// The pull requests Linear follows, as the shelf keeps them.
function followed(pullRequests) {
  return pullRequests.filter((pr) => pr.comments.nodes.some((comment) => comment.author?.login === LINEAR)).map((pr) => ({
    number: pr.number,
    title: pr.title,
    url: pr.url,
    failing: FAILING.has(pr.commits.nodes[0]?.commit.statusCheckRollup?.state),
    approved: pr.reviewDecision === "APPROVED",
  }));
}

function failingCount(reviews) {
  return reviews.mine.filter((pr) => pr.failing).length;
}

function has(pullRequests, pr) {
  return pullRequests.some((other) => other.url === pr.url);
}

// Whether a pull request already was `what` (failing, approved) in the answer before.
function was(pullRequests, pr, what) {
  return pullRequests.some((other) => other.url === pr.url && other[what]);
}

function event(title, pr, level) {
  return { title, body: `#${pr.number} ${pr.title}`, level };
}
