#!/usr/bin/env bash
# herdr-app's new-chat picker (mods/tree/new-chat.sh): fzf asks the machine (the one you are on
# first, then this computer, then every other connected one), then a git repository on it (the ones
# used there first, then every one found under its home, each once), and writes "machine<TAB>folder"
# to the choice file. Esc at either list writes nothing. A pick while the machine is still searched
# counts, and the repositories found there last time are offered before the search ends.
# Runs the script with fzf and hc faked on PATH; each machine's home is a scratch folder.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
scratch=$(mktemp -d /tmp/herdr-app-tree-new-chat.XXXXXX)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/bin" "$scratch/box/code/api/.git" "$scratch/box/code/web/.git" "$scratch/box/node_modules/x/.git" "$scratch/box/.cache/y/.git"

# fzf: logs what it was offered, then picks the line holding the next word in $PICKS (none: esc).
# With $QUICK, it picks as soon as such a line arrives, as a person does from the used ones.
cat > "$scratch/bin/fzf" <<'FAKE'
#!/usr/bin/env bash
n=$(cat "$SCRATCH/fzf-calls" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$SCRATCH/fzf-calls"
word=$(cut -d' ' -f"$n" <<<"$PICKS")
if [ -n "${QUICK:-}" ] && [ -n "$word" ]; then
  while IFS= read -r line; do printf '%s\n' "$line" >> "$SCRATCH/offered-$n"; case "$line" in *"$word"*) printf '%s\n' "$line"; exit 0;; esac; done
fi
input=$(cat)
printf '%s\n' "$input" > "$SCRATCH/offered-$n"
[ -n "$word" ] || exit 130
grep -m1 -- "$word" <<<"$input"
FAKE
# hc: two connected machines and a temporary one; box's commands run with box's home.
cat > "$scratch/bin/hc" <<'FAKE'
#!/usr/bin/env bash
if [ "$1 $2" = "machine ls" ]; then echo '{"machines":[{"name":"box","state":"connected"},{"name":"lab","state":"connected"},{"name":"tmp","state":"connected","temporary":true}]}'; exit; fi
if [ "$1" = exec ]; then shift 3; [ "$1" = -- ] && shift; sleep "${SEARCH_SECONDS:-0}"; HOME="$SCRATCH/box" exec "$@"; fi
exit 1
FAKE
chmod +x "$scratch/bin/"*
export PATH="$scratch/bin:$PATH" SCRATCH="$scratch" XDG_CACHE_HOME="$scratch/cache"
choice="$scratch/choice"
used=$'box\t/srv/old\n-\t/p/js\nbox\t'"$scratch/box/code/web"

PICKS="box api" bash "$dotfiles/herdr-app/.config/herdr-app/mods/tree/new-chat.sh" "$choice" box "New chat" "$used"
[ "$(cat "$scratch/offered-1")" = $'box\nlocal\nlab' ] || { echo "FAIL: machines offered were: $(cat "$scratch/offered-1")"; exit 1; }
offered=$(cut -f2 "$scratch/offered-2")
want=$'/srv/old\n'"$scratch/box/code/web"$'\n'"$scratch/box/code/api"
[ "$offered" = "$want" ] || { echo "FAIL: repositories offered were: $offered"; exit 1; }
[ "$(cat "$choice")" = $'box\t'"$scratch/box/code/api" ] || { echo "FAIL: the choice was: $(cat "$choice")"; exit 1; }

rm "$scratch/fzf-calls"
PICKS="local" bash "$dotfiles/herdr-app/.config/herdr-app/mods/tree/new-chat.sh" "$choice" "" "New chat" "$used"
[ ! -s "$choice" ] || { echo "FAIL: esc at the repositories still chose: $(cat "$choice")"; exit 1; }
[ "$(head -1 "$scratch/offered-2" | cut -f2)" = /p/js ] || { echo "FAIL: this computer's used repository wasn't first"; exit 1; }

# Picked while the machine is still searched: it starts there, at once.
rm -f "$scratch/fzf-calls" "$scratch"/offered-*
started=$SECONDS
QUICK=1 SEARCH_SECONDS=3 PICKS="box web" bash "$dotfiles/herdr-app/.config/herdr-app/mods/tree/new-chat.sh" "$choice" box "New chat" "$used"
[ "$(cat "$choice")" = $'box\t'"$scratch/box/code/web" ] || { echo "FAIL: a pick during the search chose: $(cat "$choice")"; exit 1; }
[ $((SECONDS - started)) -lt 3 ] || { echo "FAIL: a pick during the search waited it out"; exit 1; }

# Those found last time are offered before the search ends.
rm -f "$scratch/fzf-calls" "$scratch"/offered-*
QUICK=1 SEARCH_SECONDS=3 PICKS="box api" bash "$dotfiles/herdr-app/.config/herdr-app/mods/tree/new-chat.sh" "$choice" box "New chat" "$used"
[ "$(cat "$choice")" = $'box\t'"$scratch/box/code/api" ] || { echo "FAIL: a repository found last time wasn't offered at once: $(cat "$choice")"; exit 1; }
echo "ok herdr-app tree new chat"
