#!/usr/bin/env bash
# The scripts behind the Rex tree's worktrees, on real repositories: which worktrees and branches are offered, here and on
# another machine, what is made of a pick, and that deleting one loses nothing it did not say, nor what is locked or in use.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
# Resolved, as git tells a folder of /tmp by its real path.
lab=$(cd "$(mktemp -d)" && pwd -P)
trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$lab"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
is() { [ "$1" = "$2" ] || fail "$3: $(printf '\n%s\ninstead of\n%s' "$1" "$2")"; }
export HOME=$lab/home PATH="$lab/bin:$PATH" LAB=$lab
export GIT_CONFIG_GLOBAL=$lab/gitconfig GIT_CONFIG_NOSYSTEM=1
mkdir -p "$lab/bin" "$HOME" "$lab/devbox"
git config --file "$lab/gitconfig" user.name test; git config --file "$lab/gitconfig" user.email test@localhost
git config --file "$lab/gitconfig" protocol.file.allow always
stand_in() { cat > "$lab/bin/$1"; chmod +x "$lab/bin/$1"; }
# The other machine is a home of its own on this one.
stand_in ssh <<'S'
#!/bin/bash
while [ "$1" = -o ]; do shift 2; done
[ "$1" = devbox.host ] || exit 255
HOME=$LAB/devbox exec sh -c "$2"
S
# It picks the row that has the text in $LAB/choice, else that text is a name no row has.
stand_in fzf <<'S'
#!/bin/bash
rows=$(cat); printf '%s\n' "$rows" >> "$LAB/offered"
choice=$(sed -n 1p "$LAB/choice"); sed -i '' 1d "$LAB/choice"
row=$(grep -F -- "$choice" <<<"$rows" | head -1)
case " $* " in *" --print-query "*) printf '%s\n' "$choice" ;; esac
[ -n "$row" ] || exit 1
printf '%s\n' "$row"
S
stand_in gh <<'S'
#!/bin/sh
case "$*" in *merged*) echo MERGED ;; *) exit 1 ;; esac
S

git init -q --bare -b main "$lab/example/app.git"
git clone -q "$lab/example/app.git" "$HOME/app" 2>/dev/null
app=$HOME/app
echo '{"worktree":{"setup":"make setup"}}' > "$app/paseo.json"
git -C "$app" add . && git -C "$app" commit -qm start && git -C "$app" push -q origin main
git clone -q "$lab/example/app.git" "$lab/devbox/code/app"
git -C "$app" branch waiting
git -C "$app" push -q origin main:elsewhere && git -C "$app" fetch -q

machines=$'local\t\ndevbox\tdevbox.host'
worktree() { bash "$repo/rex/.config/rex/tree/worktree.sh" "$@"; }
# picks TEXT...: the answer to picking each in turn.
picks() { printf '%s\n' "$@" > "$lab/choice"; : > "$lab/answer"; : > "$lab/offered"; worktree pick "$lab/answer" "$machines" local "$app" 2>/dev/null; cat "$lab/answer"; }

# A branch none holds gets a worktree beside the repository, and what it is set up with.
is "$(picks waiting)" "$(printf 'local\t%s\tmake setup' "$HOME/app-waiting")" "the worktree of a branch is wrong"
is "$(git -C "$HOME/app-waiting" branch --show-current)" waiting "the worktree is on another branch"
grep -qF "⑂ main  ~/app" "$lab/offered" || fail "the main checkout is not offered"
grep -qF "· devbox" "$lab/offered" || fail "the repository on the other machine is not offered"
# One that is there is only opened, without its setup.
is "$(picks app-waiting)" "$(printf 'local\t%s\t' "$HOME/app-waiting")" "a worktree that is there is not just opened"
# A remote's branch is tracked; a new name asks which machine.
picks elsewhere >/dev/null
is "$(git -C "$HOME/app-elsewhere" rev-parse --abbrev-ref '@{upstream}')" origin/elsewhere "a remote's branch is not tracked"
is "$(picks feature/new-one devbox)" "$(printf 'devbox\t%s\tmake setup' "$lab/devbox/code/app-new-one")" "a new branch on the other machine is wrong"
[ -d "$lab/devbox/code/app-new-one" ] || fail "no worktree on the other machine"

facts() { bash "$repo/rex/.config/rex/tree/worktree-remove.sh" facts "$1"; }
fact() { facts "$1" | sed -n "s/^$2	//p"; }
delete() { bash "$repo/rex/.config/rex/tree/worktree-remove.sh" delete "$1" "${2:-}"; }
new() { git -C "$app" worktree add -q -b "$1" "$HOME/app-$1" 2>/dev/null; }
gone() { [ ! -e "$HOME/app-$1" ] || fail "$2"; }
stays() { [ -e "$HOME/app-$1" ] || fail "$2"; }

[ -n "$(fact "$app" refused)" ] || fail "the main checkout may be deleted"
[ "$(delete "$app")" != . ] && [ -e "$app/paseo.json" ] || fail "the main checkout was deleted"

# Clean and pushed: folder and branch go. A branch with commits of its own stays.
is "$(delete "$HOME/app-waiting")" . "a clean worktree was not deleted"
gone waiting "the folder stayed"
! git -C "$app" show-ref --quiet refs/heads/waiting || fail "its branch stayed"
new ahead; git -C "$HOME/app-ahead" commit -q --allow-empty -m mine
is "$(fact "$HOME/app-ahead" unpushed)" 1 "a commit on no remote is not told"
is "$(delete "$HOME/app-ahead")" . "a worktree whose branch stays was not deleted"
gone ahead "the folder stayed"
git -C "$app" show-ref --quiet refs/heads/ahead || fail "a branch with commits on no remote was deleted"

# The remote's branch goes only once its pull request merged.
for name in open merged; do new $name; git -C "$HOME/app-$name" push -q -u origin $name 2>/dev/null; is "$(delete "$HOME/app-$name")" . "$name was not deleted"; done
git -C "$lab/example/app.git" show-ref --quiet refs/heads/open || fail "a remote branch still open was deleted"
! git -C "$lab/example/app.git" show-ref --quiet refs/heads/merged || fail "a merged remote branch stayed"

# What would be lost must have been told.
new dirty; echo mine > "$HOME/app-dirty/file"
is "$(fact "$HOME/app-dirty" lost)" "uncommitted changes" "uncommitted changes are not told"
delete "$HOME/app-dirty" | grep -q "It changed since" || fail "changes made since were not told"
stays dirty "changes nobody was told of were deleted"
is "$(delete "$HOME/app-dirty" "uncommitted changes")" . "a worktree whose loss was agreed to was not deleted"
gone dirty "the folder stayed"
git init -q -b main "$lab/module" && git -C "$lab/module" commit -q --allow-empty -m module
new parts; git -C "$HOME/app-parts" submodule --quiet add "$lab/module" part 2>/dev/null; git -C "$HOME/app-parts" commit -qm part
is "$(fact "$HOME/app-parts" lost)" "" "a pushed submodule counts as lost"
git -C "$HOME/app-parts/part" commit -q --allow-empty -m mine
fact "$HOME/app-parts" lost | grep -qF "unpushed commits in part" || fail "a submodule's own commits are not told"

# Locked by someone, by a Claude that runs, by one that ended.
new locked; git -C "$app" worktree lock --reason "on a disk" "$HOME/app-locked"
is "$(fact "$HOME/app-locked" refused)" "This worktree is locked: on a disk" "a lock is not told"
delete "$HOME/app-locked" >/dev/null; stays locked "a locked worktree was deleted"
new running; git -C "$app" worktree lock --reason "claude session x (pid $$ start 1)" "$HOME/app-running"
delete "$HOME/app-running" | grep -q "still uses it" || fail "a Claude at work in it is not told"
stays running "the worktree of a Claude at work was deleted"
new ended; git -C "$app" worktree lock --reason "claude session x (pid $(sh -c 'echo $$') start 1)" "$HOME/app-ended"
is "$(delete "$HOME/app-ended")" . "the lock of a Claude that ended holds"
# A program that ends a moment later is waited for.
new busy; (cd "$HOME/app-busy" && exec sleep 3) &
sleep 0.3; is "$(delete "$HOME/app-busy")" . "a program that ends was not waited for"
gone busy "the folder stayed"

# Asked first: only enter agrees.
new asked; : > "$lab/answer"
worktree remove "$lab/answer" "$machines" local "$HOME/app-asked" <<<n >/dev/null
[ ! -s "$lab/answer" ] || fail "another key than enter agreed"
worktree remove "$lab/answer" "$machines" local "$HOME/app-asked" <<<"" >/dev/null
is "$(cat "$lab/answer")" "$(printf 'local\t%s\t' "$HOME/app-asked")" "enter did not agree"
echo ok
