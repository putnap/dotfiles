#!/usr/bin/env bash
# The linear mod runs the herdr-linear at app/<its LINEAR_VERSION>/, and downloads one when
# that is missing; the Stowed link there and the flake's package must name the same version.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

mod=$(sed -n 's/^export const LINEAR_VERSION = "\(.*\)";$/\1/p' "$dotfiles/herdr-app/.config/herdr-app/mods/linear/main.js")
flake=$(awk '/pname = "herdr-linear"/ { getline; print }' "$dotfiles/nix/.config/nix/flake.nix" | sed -n 's/.*version = "\(.*\)";/\1/p')
link=$dotfiles/herdr-app/.local/share/herdr-linear/app/$mod/herdr-linear

[ -n "$mod" ] || fail "no LINEAR_VERSION in the mod"
[ "$mod" = "$flake" ] || fail "the mod wants $mod, the flake builds $flake"
[ -L "$link" ] || fail "no link at app/$mod/herdr-linear: the mod would download its own"
[ "$(readlink "$link")" = /run/current-system/sw/bin/herdr-linear ] || fail "app/$mod/herdr-linear points elsewhere: $(readlink "$link")"

echo "PASS herdr-app linear version"
