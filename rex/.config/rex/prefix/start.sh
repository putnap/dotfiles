#!/usr/bin/env bash
# Runs the popup of the keys after ctrl+\ (main.js) in its pane. What went wrong stays until it was read, as the pane goes when this ends.
PATH=$PATH:/run/current-system/sw/bin:/opt/homebrew/bin
here=$(cd "$(dirname "$0")" && pwd -P)
bun "$here/main.js" "$@" && exit
printf '\n  any key closes this '
read -r -s -n 1
