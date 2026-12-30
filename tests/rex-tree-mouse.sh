#!/usr/bin/env bash
# What the Rex tree does under the mouse before a click: the row and the button lit, and what a button is said. And the
# list its search opens, and the names it gives the sessions, by which Rex's own lists tell chats apart.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
start_servers
start_agents
open_project Connect

ROW=hovered BUTTON=button
has_no_card() { ! has_card "$@"; }
over() { mouse from="$1" moves=1 column="$(($2 - 1))"; }

uber=$(line_of "Uber provider url")
has_no_card "$uber" "$ROW" || fail "a row is lit without the mouse"
over "$((uber + 1))" 8
until_true has_card "$uber" "$ROW" || fail "the row under the mouse is not lit: $(cat "$lab/cards "*)"
has_card "$((uber + 1))" "$ROW" || fail "a chat's second line is not lit with its first"
between_lines() { awk -v seam="$(($1 * 20))" 'index($1, "mark:blocked") == 1 && $3 < seam && seam < $5 { found = 1 } END { exit !found }' "$lab/cards $(block "$connect" tree)"; }
between_lines "$uber" || fail "a chat's mark is not between its two lines: $(cat "$lab/cards "*)"
working=$(line_of Working)
over "$working" 8
until_true has_card "$working" "$ROW" || fail "a heading is not lit"
has_no_card "$uber" "$ROW" || fail "the row the mouse left is still lit"
heading=$(line_of Connect) plus=$'\xee\xa9\xa0'
over "$heading" "$(column_of "$heading" "$plus")"
until_true has_card "$heading" "$BUTTON" || fail "a button under the mouse is not lit"
# An icon is wider than its cell, to the right. A cell is 8 points wide here.
around_icon() { awk -v cell="$(($1 * 8))" '$1 == "button" && $2 > cell - 16 && $4 > cell + 8 { found = 1 } END { exit !found }' "$lab/cards $(block "$connect" tree)"; }
around_icon "$(column_of "$heading" "$plus")" || fail "a lit button is not centred on its icon: $(cat "$lab/cards "*)"
over 1 "$(column_of 1 $'\xee\xa9\xad')"
until_true shows "Go to a chat  ⌘P" || fail "a button at the top does not say what it does, and its key"
over 1 "$(column_of 1 $'\xf3\xb0\x98\xb3')"
until_true shows "Commands  ⌘⇧P" || fail "a button does not say Rex's own key"
over 1 "$(column_of 1 $'\xf3\xb0\xa4\x8c')"
until_true shows "New chat " || fail "a button without a key does not say what it does"
over 1 44
until_true hides "Go to a chat" || fail "the words stayed when the mouse left"
has_no_card 1 "$BUTTON" || fail "a button stayed lit when the mouse left"

# Where the mouse rests the tree says more, in its first two lines, and nothing else moves: neither the row nor the focus.
long="A title far too long for this tree, so it goes on to a second line"
lengthy=$(new_session Connect --shell none -c "$worktree" -- "$lab/agent.sh" working "$long")
until_true shows "A title far too long" || fail "the chat with a long title is not listed"
sleep 1
says() { screen | head -2 | grep -qF -- "$1"; }
# rests_on LINE COLUMN TEXT
rests_on() { over "$1" "$2"; until_true says "$3" || fail "resting on line $1, column $2 does not say: $3"; }
in_focus() { here session inspect "$connect" --json | jq -r '.active_window_id as $w | .windows[] | select(.window_id == $w) | .focused_block_id'; }
focus_before=$(in_focus)
# Without what moves by itself: the dots of a chat that waits, and its minutes.
rows_below() { screen | sed 1,2d | perl -CSD -pe 's/[\x{2800}-\x{28ff}]//g; s/<?1m//; s/\s+$/\n/'; }
row=$(line_of "A title far too long"); rows_before=$(rows_below)
over "$row" 12
! says "it goes on to a second line" || fail "a tip shows before the mouse rests"
until_true says "it goes on to a second line" || fail "a title that is cut is not told in full: $(screen | head -2)"
has_card "$row" "$ROW" || fail "the row with a tip is not lit"
[ "$(rows_below)" = "$rows_before" ] || fail "a tip moved the rows below it"
rests_on "$((row + 1))" "$(column_of "$((row + 1))" "●")" "+1 −0"
! says "second line" || fail "a tip stays on the second line"
rests_on "$((row + 1))" "$(column_of "$((row + 1))" $'\xee\xa9\xa4')" "#1 open"
rests_on "$row" "$(column_of "$row" "m")" "Working since $(date +%H):"
rests_on "$(line_of "Uber provider url")" 7 "Needs you"
rests_on "$(line_of "Trendyol catalog")" 7 "Ready for review · click when reviewed"
[ "$(in_focus)" = "$focus_before" ] || fail "a tip took the focus"
over 1 44
until_true eval '! says "Ready for review"' || fail "a tip stayed when the mouse left"
has_icons_again() { screen | head -1 | grep -q $'\xee\xa9\xad'; }
has_icons_again || fail "a tip left the first line without its icons"
here session kill "$lengthy" >/dev/null; until_true hides "A title far too long" || fail "the chat stayed"

# The tab wears the title of the pane in focus, so the tree has that of the chat beside it: a click changes nothing there.
title_of() { here block call title -b "$1" | jq -r .title; }
wears_chats_title() { [ "$(title_of "$(block "$wolt" tree)")" = "Wolt live orders" ]; }
here do -e 'rex.session.focus_block{ session_id = "'"$wolt"'", block_id = "'"$(block "$wolt" shell)"'" }' >/dev/null
until_true wears_chats_title || fail "a chat's tree is titled $(title_of "$(block "$wolt" tree)")"

# A pane made smaller drops its top lines; all are there again once it grew back.
has_icons() { screen | head -1 | grep -q $'\xee\xa9\xad'; }
has_icons || fail "the tree has no icons at the top"
names_shown() { screen | grep -oE "Uber provider url|Rex sidebar|Wolt live orders" | sort; }
before_resize=$(names_shown)
shown "$(block "$connect" tree)" 44 41; sleep 0.6
has_icons || fail "a smaller tree lost its icons"
[ "$(names_shown)" = "$before_resize" ] || fail "a smaller tree does not show the same chats"
shown "$(block "$connect" tree)" 44 44; sleep 0.6
has_icons || fail "the tree lost its icons once it grew back"
[ "$(names_shown)" = "$before_resize" ] || fail "a tree that grew back does not show the same chats"

# A heading folds the chat you are in too.
here do -e 'rex.session.focus_block{ session_id = "'"$wolt"'", block_id = "'"$(block "$wolt" shell)"'" }' >/dev/null
before=$connect connect=$wolt
until_true block "$connect" tree && shown "$(block "$connect" tree)" 44 44
until_true shows "Wolt live orders" || fail "a chat's own tree does not show it"
click "$(line_of Working)"
until_true hides "Wolt live orders" || fail "a heading does not fold the chat you are in"
click "$(line_of Working)"
until_true shows "Wolt live orders" || fail "a heading does not unfold"
click "$(line_of Working)"
until_true hides "Wolt live orders" || fail "a heading does not fold again"
here do search -s "$connect" >/dev/null
until_true asks "Wolt live orders" || fail "the search offers no chat"
pick_first() { type_in "wolt live"; sleep 0.5; type_in $'\r'; }
pick_first
until_true shows "Wolt live orders" || fail "a chat gone to stays folded away"
connect=$before

# A double click on the edge narrows the tree, or widens it again; one click there does nothing, whatever row it is on.
is_strip() { ! screen | grep -qF Projects; }
is_wide() { screen | grep -qF Projects; }
share() { here session inspect "$connect" --json | jq '[.. | objects | select(.block_id? == "'"$(block "$connect" tree)"'" and .rect?)][0].rect[2] * 1000 | round'; }
is_narrower() { [ "$(share)" -lt "$((wide * 2 / 3))" ]; }
is_as_wide() { [ "$(share)" -ge "$((wide * 9 / 10))" ]; }
wide=$(share)
at_edge=$(line_of "Trendyol catalog")
here focus -s "$trendyol" "$(here block list -s "$trendyol" --json | jq -r 'last(.blocks[] | select(.label == "shell") | .block_id)')" >/dev/null
click_at "$at_edge" 44; sleep 1
! brought "$trendyol" "Trendyol catalog" || fail "a click on the edge went to the chat on its line"
is_as_wide || fail "one click on the edge narrowed the tree"
mouse from="$at_edge" to="$at_edge" column=43 twice=1
until_true is_narrower || fail "a double click on the edge did not narrow the tree"
shown "$(block "$connect" tree)" 18 44; until_true is_strip || fail "the narrowed tree is no strip"
sleep 0.6; mouse from=5 to=5 column=17 twice=1
until_true is_as_wide || fail "a double click on the edge did not widen the tree"
shown "$(block "$connect" tree)" 44 44; until_true is_wide || fail "the tree did not widen"

# The search offers every chat, by its title and place.
click_at 1 "$(column_of 1 $'\xee\xa9\xad')"
until_true popup || fail "the search opened nothing"
until_true asks "Rex sidebar" || fail "a chat is not offered: $(here block capture -b "$(popup)")"
asks "Dotfiles · local" || fail "a chat's place is not told"
type_in "wolt live"; sleep 0.5
until_true asks "Wolt live orders" || fail "the search lost its match"
type_in $'\r'
until_true no_popup || fail "the search stayed open"
until_true brought "$wolt" "Wolt live orders" || fail "the chat picked was not brought forward"
here do search -s "$connect" >/dev/null
until_true popup || fail "the key for the search opened nothing"
until_true asks "Wolt live orders" || fail "the key for the search offers no chat"
type_in $'\e'; until_true no_popup || fail "esc did not close the search"

# A session is named after its project and its chat, and the name follows the chat's.
name_of() { here session list --json | jq -r --arg id "$1" '.sessions[] | select(.session_id == $id) | .label'; }
is_named() { [ "$(name_of "$1")" = "$2" ]; }
until_true is_named "$wolt" "Connect › Wolt live orders" || fail "a chat's session is named $(name_of "$wolt")"
is_named "$connect" Connect || fail "a session without a chat is named $(name_of "$connect")"
named=$(new_session Connect --shell none -c "$lab" -- "$lab/bin/claude" --resume named)
until_true is_named "$named" "Connect › Chat named" || fail "a new chat's session is named $(name_of "$named")"
here block call write "$(jq -n --arg data $'title Another name\r' '{$data}')" -b "$(block "$named" shell)" >/dev/null
until_true is_named "$named" "Connect › Another name" || fail "the session did not follow its chat's name"
echo ok
