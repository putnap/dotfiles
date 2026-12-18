#!/usr/bin/env bash
# Claude's main-checkout hook (agents/.config/agent-setup/main-checkout-hook.sh): in a repository
# that uses worktrees, an edit, a commit or a new branch in the main checkout is refused with the
# way out, a worktree; the same in a worktree goes through, and so do reads, an ignored file and
# a repository with no worktrees, where working on the main checkout is the normal way. The
# dotfiles are edited on their main checkout, worktrees or not, so a change can be tried at once.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
hook=$dotfiles/agents/.config/agent-setup/main-checkout-hook.sh
scratch=$(cd "$(mktemp -d /tmp/agent-main-checkout.XXXXXX)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

for repo in app solo dotfiles; do
  git init -q -b main "$scratch/$repo"
  git -C "$scratch/$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m first
done
printf 'scratch/\n' > "$scratch/app/.gitignore"
git -C "$scratch/app" worktree add -q "$scratch/app-fix" -b fix
git -C "$scratch/dotfiles" worktree add -q "$scratch/dotfiles-fix" -b fix

edit() { jq -cn --arg path "$1" '{tool_name:"Edit",tool_input:{file_path:$path}}'; }
bash_in() { jq -cn --arg cwd "$1" --arg command "$2" '{tool_name:"Bash",cwd:$cwd,tool_input:{command:$command}}'; }
refused() { ! HOME=$scratch bash "$hook" <<< "$1" 2> "$scratch/said" || fail "$2 went through"; grep -q EnterWorktree "$scratch/said" || fail "$2 was refused without the way out"; }
allowed() { HOME=$scratch bash "$hook" <<< "$1" 2> "$scratch/said" || fail "$2 was refused: $(cat "$scratch/said")"; }

refused "$(edit "$scratch/app/src/new/file.ts")" "an edit in the main checkout"
refused "$(bash_in "$scratch/app" "git add -A && git commit -m x")" "a commit in the main checkout"
refused "$(bash_in "$scratch/app" "git switch -c feat/x")" "a new branch in the main checkout"
allowed "$(edit "$scratch/app-fix/src/file.ts")" "an edit in a worktree"
allowed "$(bash_in "$scratch/app-fix" "git commit -m x")" "a commit in a worktree"
allowed "$(bash_in "$scratch/app" "git status && git pull")" "reading and pulling in the main checkout"
allowed "$(edit "$scratch/app/scratch/notes.md")" "an ignored file in the main checkout"
allowed "$(edit "$scratch/solo/file.ts")" "an edit in a repository with no worktrees"
allowed "$(edit "$scratch/outside.txt")" "an edit outside git"
allowed "$(edit "$scratch/dotfiles/zsh/.zshrc")" "an edit in the dotfiles' main checkout"
allowed "$(bash_in "$scratch/dotfiles" "git commit -m x")" "a commit in the dotfiles' main checkout"
allowed "$(jq -cn '{tool_name:"Read",tool_input:{file_path:"/x"}}')" "a read"
echo "ok agent main checkout"
