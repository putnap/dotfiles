#!/usr/bin/env bash
# Herdr won't import across mod folders, so git-worktree and linear-hub each hold create.js
# (making a worktree). The copies must stay the same.
set -euo pipefail
mods=$(cd "$(dirname "$0")/.." && pwd -P)/herdr-app/.config/herdr-app/mods
if ! diff -u "$mods/git-worktree/create.js" "$mods/linear-hub/create.js"; then
  echo "FAIL: git-worktree/create.js and linear-hub/create.js differ"
  exit 1
fi
echo "ok: create.js is the same in git-worktree and linear-hub"
