# What git and GitHub say of folders on this machine, or of pull requests, one line for each that has an answer; a last
# line of "." says that all were asked. git.lua runs it: sh -c SCRIPT sh checkouts|pull_requests FOLDER..., or made URL...
PATH=$PATH:/run/current-system/sw/bin:/opt/homebrew/bin
export GIT_OPTIONAL_LOCKS=0 GH_PROMPT_DISABLED=1

# folder, repository, its main checkout, branch, "changed" with uncommitted changes, the checkout, lines added, lines removed
checkouts() {
  cd "$1" || return
  common=$(git rev-parse --path-format=absolute --git-common-dir) || return
  changed=$([ -z "$(git status --porcelain --untracked-files=no)" ] || echo changed)
  main=${common%/.git}
  lines=$(git diff HEAD --numstat | awk '{ added += $1; removed += $2 } END { printf "%d\t%d", added, removed }')
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "${main##*/}" "$main" "$(git branch --show-current)" "$changed" "$(git rev-parse --show-toplevel)" "$lines"
}

pull_requests() {
  cd "$1" && made "$1" ''
}

# folder or address, state, "failing" or "running" checks, where it is reviewed (Linear's page of it, else GitHub's), its Linear
# issue, number, title
made() {
  said=$(gh pr view ${2-"$1"} --json state,isDraft,url,body,comments,statusCheckRollup,number,title --jq 'def linked($page): [.body, .comments[].body] | join(" ") | [match("https://linear\\.app/[\\w-]+/" + $page).string][0]; def checks: [.statusCheckRollup[] | (.conclusion // "") + (.state // "") + (.status // "")]; [
    (if .state != "OPEN" then .state | ascii_downcase elif .isDraft then "draft" else "open" end),
    (if any(checks[]; test("FAIL|ERROR|TIMED_OUT|ACTION_REQUIRED")) then "failing" elif any(checks[]; test("PENDING|QUEUED|IN_PROGRESS|WAITING")) then "running" else "" end),
    (linked("review/[\\w-]+") // .url),
    (linked("issue/[A-Za-z]+-[0-9]+") // ""),
    .number, .title
  ] | @tsv') || return
  printf '%s\t%s\n' "$1" "$said"
}

ask=$1
shift
for item; do
  ("$ask" "$item")
done 2>/dev/null
echo .
