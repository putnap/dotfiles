#!/usr/bin/env bash
# `herdr-app check` loads each mod once to report what's wrong. The mods that start helpers
# (git, gh, lsof, the Keychain) skip them while checking(), so a check runs nothing for real.
set -euo pipefail
mods=$(cd "$(dirname "$0")/.." && pwd -P)/herdr-app/.config/herdr-app/mods

failed=0
for mod in tree git-worktree linear-hub; do
  out=$(herdr-app check "$mods/$mod" 2>&1)
  if ! grep -q "check passed: .*/$mod$" <<<"$out" || grep -q "the child runs for real" <<<"$out"; then
    echo "FAIL $mod: $out"
    failed=1
  fi
done
[ "$failed" = 0 ] && echo "ok: tree, git-worktree and linear-hub check without running commands"
exit "$failed"
