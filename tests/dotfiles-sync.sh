#!/usr/bin/env bash
# scripts/dotfiles-sync.sh, which .zshrc starts with every new shell: a commit on GitHub arrives and is
# applied, a second shell inside the wait does nothing, and a pull or apply that fails says so and is
# tried again. Runs the real script and real git, with the home, "GitHub" and apply.sh in a scratch folder.
set -euo pipefail
script=$(cd "$(dirname "$0")/.." && pwd -P)/scripts/dotfiles-sync.sh
scratch=$(mktemp -d /tmp/dotfiles-sync.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
export HOME=$scratch/home
state=$HOME/.local/state/dotfiles-sync
mkdir -p "$HOME"

commit() { git -C "$1" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m "$2"; }
sync() { bash "$script" || true; }
# As if the last run began long ago.
wait_out() { rmdir "$state"/turn-*; }
applies() { wc -l < "$HOME/applies" | tr -d ' '; }
fail() { echo "FAIL: $1"; cat "$state/log" 2>/dev/null; exit 1; }

# "GitHub", an author's checkout that pushes to it, and this machine's checkout.
git init -q --bare -b main "$scratch/github"
git clone -q "$scratch/github" "$scratch/author" 2>/dev/null
mkdir -p "$scratch/author/agents/.config/agent-setup"
printf 'echo "$@" >> "$HOME/applies"\n[ ! -e "$HOME/apply-breaks" ]\n' > "$scratch/author/agents/.config/agent-setup/apply.sh"
git -C "$scratch/author" add . && commit "$scratch/author" "first" && git -C "$scratch/author" push -q origin HEAD:main
git clone -q "$scratch/github" "$HOME/dotfiles"

# Nothing new: no apply, nothing to say.
sync
[ ! -e "$HOME/applies" ] && [ ! -e "$state/notice" ] || fail "a run with nothing new applied or left a notice"
grep -q 'step=pull result=ok' "$state/log" || fail "the run was not logged"

# A new commit inside the wait stays on GitHub.
commit "$scratch/author" "second" && git -C "$scratch/author" push -q origin HEAD:main
sync
[ "$(git -C "$HOME/dotfiles" log -1 --format=%s)" = first ] || fail "a second run inside the wait pulled"

# After the wait it arrives and is applied once, past pull.rebase and an uncommitted change elsewhere.
git config --global pull.rebase true
echo edited >> "$HOME/dotfiles/agents/.config/agent-setup/apply.sh.notes"
git -C "$HOME/dotfiles" add -N agents/.config/agent-setup/apply.sh.notes
wait_out; sync
[ "$(git -C "$HOME/dotfiles" log -1 --format=%s)" = second ] || fail "the new commit did not arrive"
[ "$(applies)" = 1 ] || fail "the new commit was not applied once"
grep -q -- "--repo $HOME/dotfiles --apply --integrations" "$HOME/applies" || fail "apply.sh got other arguments"
grep -q 'now at .* second' "$state/notice" || fail "the notice does not name the new commit"
rm "$state/notice"

# An apply that fails says so, and the next run tries it again with nothing new to pull.
touch "$HOME/apply-breaks"
commit "$scratch/author" "third" && git -C "$scratch/author" push -q origin HEAD:main
wait_out; sync
grep -q 'apply failed' "$state/notice" && grep -q 'step=apply result=failed' "$state/log" || fail "a failed apply was not reported"
rm "$HOME/apply-breaks" "$state/notice"
wait_out; sync
[ "$(applies)" = 3 ] && grep -q 'now at .* third' "$state/notice" || fail "the failed apply was not tried again"
rm "$state/notice"

# Many shells open at once, long after the last run: one of them pulls.
mkdir -p "$state/turn" && touch -t 202001010000 "$state/turn"
wait_out; : > "$state/log"
for _ in $(seq 12); do sync & done; wait
[ "$(grep -c step=pull "$state/log")" = 1 ] || fail "$(grep -c step=pull "$state/log") of 12 shells opened together pulled"
[ ! -e "$state/turn" ] || fail "an old turn's folder was left behind"

# History that parted from GitHub's is left alone and reported with git's own words.
commit "$HOME/dotfiles" "local" 
commit "$scratch/author" "fourth" && git -C "$scratch/author" push -q origin HEAD:main
wait_out; sync
[ "$(git -C "$HOME/dotfiles" log -1 --format=%s)" = local ] || fail "a parted history was changed"
grep -q 'pull failed' "$state/notice" && grep -qi 'fast-forward' "$state/log" || fail "a failed pull was not reported"
[ "$(applies)" = 3 ] || fail "a failed pull still applied"

echo "ok: dotfiles-sync pulls, applies, waits between runs and reports failures"
