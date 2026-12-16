#!/usr/bin/env bash
# herdr-app's ctrl+\ a list (mods/keys/artifacts.sh): fzf gets every project's pages newest first,
# each shown with its day, project and name; a page's assets, a folder deeper, and hidden files
# are left out. The chosen page is opened, and esc opens nothing.
# fzf is a stub that keeps what it was given and answers the row containing $PICK; open is recorded.
set -euo pipefail
dotfiles=$(cd "$(dirname "$0")/.." && pwd -P)
pick=$dotfiles/herdr-app/.config/herdr-app/mods/keys/artifacts.sh
scratch=$(cd "$(mktemp -d /tmp/herdr-app-artifacts-pick.XXXXXX)" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

mkdir -p "$scratch/bin" "$scratch/artifacts/js/2030-01-02-plan-assets" "$scratch/artifacts/dotfiles"
cat >"$scratch/bin/fzf" <<'STUB'
#!/usr/bin/env bash
cat >"$SCRATCH/rows"
[ -n "${PICK:-}" ] || exit 130
grep -F "$PICK" "$SCRATCH/rows"
STUB
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$1" >>"$SCRATCH/opened"\n' >"$scratch/bin/open"
chmod +x "$scratch/bin/fzf" "$scratch/bin/open"
export PATH="$scratch/bin:$PATH" SCRATCH=$scratch HOME=$scratch

touch -t 203001020900 "$scratch/artifacts/js/2030-01-02-plan.html"
touch -t 203001050900 "$scratch/artifacts/dotfiles/2030-01-05-tree.html"
touch -t 203001030900 "$scratch/artifacts/js/2030-01-03 with space.html"
touch "$scratch/artifacts/js/2030-01-02-plan-assets/font.woff" "$scratch/artifacts/js/.DS_Store"

PICK=2030-01-03 bash "$pick"
shown=$(cut -f2 "$scratch/rows")
wanted=$'2030-01-05  dotfiles     2030-01-05-tree.html\n2030-01-03  js           2030-01-03 with space.html\n2030-01-02  js           2030-01-02-plan.html'
[ "$shown" = "$wanted" ] || fail "fzf was shown: $shown"
[ "$(cat "$scratch/opened")" = "$scratch/artifacts/js/2030-01-03 with space.html" ] || fail "the chosen page was not opened: $(cat "$scratch/opened")"

: >"$scratch/opened"
PICK= bash "$pick"
[ ! -s "$scratch/opened" ] || fail "esc opened a page: $(cat "$scratch/opened")"
echo "ok herdr-app artifacts pick"
