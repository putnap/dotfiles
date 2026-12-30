#!/usr/bin/env bash
# The cards behind the Rex tree's text, as the terminal is told of them: where each goes, its rounded picture, sent once.
set -euo pipefail
cd "$(dirname "$0")/.."

# In a pane of 40 by 10 cells of 8 by 20 points: a card behind lines 3 and 4, moved to lines 5 and 6, then gone.
perl -e '
  require "./rex/.config/rex/tree/cards.pl";
  for my $top (38, 78) { print show_cards(8, 20, 40, 10, ["hovered", 6, $top, 314, $top + 45]), "\n" }
  print show_cards(8, 20, 40, 10, ["hovered", 6, 78, 314, 123]), "\n", show_cards(8, 20, 40, 10), "\n";
' | python3 -I -c '
import base64, re, sys, zlib

first, moved, same, gone = sys.stdin.read().split("\n")[:4]

def told(text):
    return [(dict(pair.split("=") for pair in about.split(",")), data) for about, data in re.findall("\x1b_G([^;\x1b]*);?([^\x1b]*)\x1b", text)]

def check(right, problem):
    if not right:
        sys.exit("FAIL: " + problem)

picture, placed = told(first)
check("\x1b[2;1H" in first and placed[0]["c"] == "40" and placed[0]["r"] == "4", "the card does not start in line 2 and end in line 5: " + first[-80:])
check(int(placed[0]["z"]) < 0, "the card is not behind the text")
width, height = int(picture[0]["s"]), int(picture[0]["v"])
check((width, height) == (640, 160), f"the picture is {width} by {height}, not two pixels a point")
pixels = zlib.decompress(base64.b64decode(picture[1]))
opacity = lambda x, y: pixels[(y * width + x) * 4 + 3]
check(len(pixels) == width * height * 4, "the picture lacks pixels")
check(opacity(320, 80) > 0 and opacity(320, 30) == 0, "the card is not where its lines are")
check(opacity(12, 36) == 0 and opacity(12, 80) == opacity(320, 80), "the corner is not round")
check([about["a"] for about, _ in told(moved)] == ["d", "p"], "a card that moved is not moved with the picture it had")
check(same == "", "a card that stayed was sent again")
check([about["a"] for about, _ in told(gone)] == ["d"], "a card did not go")
'

# Every state a chat can have (rows.lua) has a drawing: the pane ends on one it lacks.
for state in blocked working done idle shell ended; do
  perl -e 'require "./rex/.config/rex/tree/cards.pl"; print show_cards(8, 20, 40, 10, ["mark:$ARGV[0]:1:6c7086", 8, 20, 32, 40])' "$state" 2>&1 |
    grep -aqF "a=t" || { echo "FAIL: no drawing for a chat that is $state"; exit 1; }
done
echo ok
