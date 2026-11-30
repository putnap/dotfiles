#!/usr/bin/env bash
# Brings this machine's dotfiles up to GitHub's and applies the agents' settings. .zshrc starts it in the
# background with every new shell; it works at most once every few minutes, however many shells open.
set -uo pipefail

REPO=$HOME/dotfiles
STATE=$HOME/.local/state/dotfiles-sync
MINUTES_BETWEEN_RUNS=5
# No terminal is attached: a pull that wants a password fails instead of waiting for one.
export GIT_TERMINAL_PROMPT=0
# apply.sh needs dasel, which on Linux is one of mise's shims; a Mac has no such folder.
export PATH="$PATH:$HOME/.local/share/mise/shims"

main() {
  mkdir -p "$STATE"
  take_turn || exit 0
  local before
  before=$(head_commit)
  # --no-rebase: with pull.rebase set, a pull refuses any uncommitted change, even in a file it leaves alone.
  must pull git -C "$REPO" pull --quiet --no-rebase --ff-only
  mark_apply_pending_since "$before"
  apply_if_pending
}

# The folder's age is the time since the last run began, and mkdir lets in only one of several shells.
take_turn() {
  find "$STATE/turn" -maxdepth 0 -mmin +"$MINUTES_BETWEEN_RUNS" -exec rmdir {} \; 2>/dev/null
  mkdir "$STATE/turn" 2>/dev/null
}

head_commit() {
  git -C "$REPO" rev-parse HEAD
}

# A file, not a variable: an apply that failed is tried again by the next run, which pulls nothing new.
mark_apply_pending_since() {
  if [ "$(head_commit)" != "$1" ]; then
    touch "$STATE/apply-pending"
  fi
}

apply_if_pending() {
  if [ -e "$STATE/apply-pending" ]; then
    must apply bash "$REPO/agents/.config/agent-setup/apply.sh" --repo "$REPO" --apply --integrations
    rm "$STATE/apply-pending"
    notice "dotfiles: now at $(git -C "$REPO" log -1 --format='%h %s'). Open a new shell for shell changes."
  fi
}

# Runs one step and logs it with what it printed. A step that fails ends the run.
must() {
  local step=$1 output result=ok
  shift
  output=$("$@" 2>&1 </dev/null) || result=failed
  printf '%s step=%s result=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$step" "$result" >> "$STATE/log"
  if [ -n "$output" ]; then
    printf '%s\n' "$output" | sed 's/^/  /' >> "$STATE/log"
  fi
  if [ "$result" = failed ]; then
    notice "dotfiles: $step failed, see $STATE/log"
    exit 1
  fi
}

# .zshrc shows this before the next prompt, then removes it.
notice() {
  printf '%s\n' "$1" > "$STATE/notice"
}

main
