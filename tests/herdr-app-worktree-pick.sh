#!/usr/bin/env bash
# herdr-app's ctrl+\ ctrl+g picker (mods/git-worktree/pick.sh) on a real repo: it lists the
# worktrees, main first, then the branches none holds (remote-only ones stripped of origin/);
# a worktree with a space selects it, one without gets a new space; a branch, a remote-only
# branch and a new name each get a worktree beside the repo and a space running paseo.json's
# setup. Another machine with the same repository (found by its origin under its home) adds
# its worktrees and branches, ending in its name: picking one opens or makes the worktree
# there. A new name asks which machine has its branch, the focused space's first.
# fzf, herdr-app and hc are stubs that answer from files and log what they were asked; the other
# machine, "lab", is hc exec run here with $scratch/lab-home as its home.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
pick=$dotfiles/herdr-app/.config/herdr-app/mods/git-worktree/pick.sh
scratch=$(mktemp -d /tmp/herdr-app-pick.XXXXXX)
# Resolved, because git reports /tmp checkouts by their real /private/tmp path.
scratch=$(cd "$scratch" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

make_stubs() {
  mkdir -p "$scratch/bin"
  # fzf: keeps the rows it was given; answers the query, and the row whose value is $PICK on
  # $PICK_MACHINE (this computer when unset). Asked for a new branch's machine (no query), it
  # answers $NEW_ON's row, else the first: enter alone.
  cat > "$scratch/bin/fzf" <<'STUB'
#!/usr/bin/env bash
if [[ " $* " != *" --print-query "* ]]; then
  cat > "$SCRATCH/places"
  if [ -n "${NEW_ON:-}" ]; then awk -F'\t' -v m="$NEW_ON" '$1 == m' "$SCRATCH/places"; else head -1 "$SCRATCH/places"; fi
  exit
fi
cat > "$SCRATCH/rows"
printf '%s\n' "${QUERY:-}"
row=$(awk -F'\t' -v v="${PICK:-}" -v m="${PICK_MACHINE:--}" 'v != "" && $2 == v && $3 == m' "$SCRATCH/rows")
[ -n "$row" ] || exit 1
printf '%s\n' "$row"
STUB
  cat > "$scratch/bin/herdr-app" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = ls ]; then cat "$SCRATCH/spaces.json"; else printf '%s\n' "$*" >> "$SCRATCH/do.log"; fi
STUB
  cat > "$scratch/bin/hc" <<'STUB'
#!/usr/bin/env bash
# hc exec --on lab --timeout 600 -- <program>: the program, here, as the lab would run it.
if [ "$1" = exec ]; then shift 6; HOME=$SCRATCH/lab-home HC_ON=lab exec "$@"; fi
if [ "$1" = machine ]; then cat "$SCRATCH/machines.json"; exit; fi
cat "$SCRATCH/${HC_ON:+lab-}terminals.json"
STUB
  chmod +x "$scratch/bin/"*
}

make_repo() {
  git init -q -b main "$scratch/origin"
  git -C "$scratch/origin" -c user.name=t -c user.email=t@e commit -q --allow-empty -m init
  git -C "$scratch/origin" branch feature/remote-only
  git clone -q "$scratch/origin" "$scratch/app"
  git -C "$scratch/app" branch feature/local
  git -C "$scratch/app" branch feature/held
  git -C "$scratch/app" worktree add -q "$scratch/app-held" feature/held
  jq -n '{worktree: {setup: "echo setup"}}' > "$scratch/app/paseo.json"
}

# The lab has its own clone, written the ssh way, somewhere else under its home.
make_lab() {
  lab=$scratch/lab-home/code/app
  git clone -q "$scratch/origin" "$lab"
  git -C "$lab" remote set-url origin git@example.com:team/app.git
  git -C "$scratch/app" remote set-url origin https://example.com/team/app
  jq -n '{machines: [{name: "lab", state: "connected", temporary: false}, {name: "down", state: "offline", temporary: false}]}' > "$scratch/machines.json"
  jq -n '{terminals: []}' > "$scratch/lab-terminals.json"
}

# One space on the held worktree (its terminal moved there from where the space was made).
make_spaces() {
  jq -n --arg app "$scratch/app" '{spaces: [{id: "sp1", folder: $app, machine: null, tabs: [{terminals: [{terminal: "t1"}]}]}]}' > "$scratch/spaces.json"
  jq -n --arg held "$scratch/app-held" '{terminals: [{address: "t1", cwd: $held}]}' > "$scratch/terminals.json"
}

run_pick() {
  : > "$scratch/do.log"
  (cd "$scratch/app" && QUERY=$1 PICK=$2 PATH=$scratch/bin:$PATH bash "$pick" </dev/null >/dev/null 2>&1) || fail "pick.sh exited $? for query '$1' pick '$2'"
}

# As the keys mod runs it from a space on the lab: the machine and the folder focused there.
# This computer's clone is then the one to find, under a home of its own.
run_pick_on_lab() {
  : > "$scratch/do.log"
  git clone -q "$scratch/origin" "$scratch/here-home/src/app"
  git -C "$scratch/here-home/src/app" remote set-url origin https://example.com/team/app.git
  (cd / && HOME=$scratch/here-home QUERY=$1 PICK=$2 PICK_MACHINE=lab PATH=$scratch/bin:$PATH bash "$pick" lab "$lab" </dev/null >/dev/null 2>&1) || fail "pick.sh on the lab exited $? for query '$1' pick '$2'"
}

expect_rows() {
  local values
  values=$(cut -f1,2,3 "$scratch/rows" | tr '\t' ' ')
  [ "$values" = "worktree $scratch/app -
worktree $scratch/app-held -
worktree $lab lab
branch feature/local -
branch feature/remote-only -
branch feature/remote-only lab" ] || fail "rows were: $values"
  shown=$(cut -f5 "$scratch/rows" | sed -n '2p;3p')
  [ "$shown" = "⑂ feature/held  $scratch/app-held
⑂ main  $lab  · lab" ] || fail "only the lab's rows end in its name: $shown"
}

expect_do() {
  grep -qxF -- "$1" "$scratch/do.log" || fail "expected herdr-app $1, got: $(cat "$scratch/do.log")"
}

expect_branch_at() {
  [ "$(git -C "$2" branch --show-current)" = "$1" ] || fail "$2 is not on $1"
}

new_space_args() {
  jq -nc --arg folder "$1" '{folder: $folder, argv: ["/bin/sh", "-c", "exec \"${SHELL:-/bin/zsh}\" -lic \"$1\"", "sh", "echo setup; exec \"$SHELL\" -l"]}'
}

export SCRATCH=$scratch
make_stubs
make_repo
make_lab
make_spaces

run_pick "" "$scratch/app-held"
expect_rows
expect_do "do space.select --id sp1"

run_pick "" "$scratch/app"
expect_do "do space.new --folder $scratch/app"

run_pick "" feature/local
expect_branch_at feature/local "$scratch/app-local"
expect_do "do space.new $(new_space_args "$scratch/app-local")"

run_pick "" feature/remote-only
expect_branch_at feature/remote-only "$scratch/app-remote-only"
[ "$(git -C "$scratch/app" rev-parse --abbrev-ref feature/remote-only@{upstream})" = origin/feature/remote-only ] ||
  fail "feature/remote-only does not track origin"

run_pick fix/brand-new ""
expect_branch_at fix/brand-new "$scratch/app-brand-new"
expect_do "do space.new $(new_space_args "$scratch/app-brand-new")"

NEW_ON=lab run_pick fix/made-for-lab ""
expect_branch_at fix/made-for-lab "$scratch/lab-home/code/app-made-for-lab"
expect_do "do space.new $(jq -nc --arg folder "$scratch/lab-home/code/app-made-for-lab" '{folder: $folder, machine: "lab"}')"

PICK_MACHINE=lab run_pick "" "$lab"
expect_do "do space.new --folder $lab --machine lab"

PICK_MACHINE=lab run_pick "" feature/remote-only
expect_branch_at feature/remote-only "$scratch/lab-home/code/app-remote-only"
expect_do "do space.new $(jq -nc --arg folder "$scratch/lab-home/code/app-remote-only" '{folder: $folder, machine: "lab"}')"

# A space on the lab whose terminal is in that worktree: the app names it lab/t1, the lab t1.
jq --arg lab "$lab" '.spaces += [{id: "lab/sp2", folder: "", machine: "lab", tabs: [{terminals: [{terminal: "lab/t1"}]}]}]' "$scratch/spaces.json" > "$scratch/spaces.next" && mv "$scratch/spaces.next" "$scratch/spaces.json"
jq -n --arg at "$scratch/lab-home/code/app-remote-only" '{terminals: [{address: "t1", cwd: $at}]}' > "$scratch/lab-terminals.json"
PICK_MACHINE=lab run_pick "" "$scratch/lab-home/code/app-remote-only"
expect_do "do space.select --id lab/sp2"

run_pick_on_lab fix/made-on-lab ""
expect_branch_at fix/made-on-lab "$scratch/lab-home/code/app-made-on-lab"
expect_do "do space.new $(jq -nc --arg folder "$scratch/lab-home/code/app-made-on-lab" '{folder: $folder, machine: "lab"}')"
[ "$(cut -f1 "$scratch/places" | tr '\n' ' ')" = "lab - " ] || fail "a new name's machines, the focused one first, were: $(cut -f1 "$scratch/places")"
grep -qF "  · this computer" "$scratch/rows" || fail "focused on the lab, this computer's rows don't say so"
if grep -F "$lab" "$scratch/rows" | grep -qF "· lab"; then fail "focused on the lab, its own rows still end in its name"; fi

echo "ok herdr-app worktree picker"
