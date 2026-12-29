#!/usr/bin/env bash
# The foot of the Rex tree: pull requests to review and in no project, the accounts, and in red what stopped working, with
# what a click on each does and the notifications of what is new.
set -euo pipefail
. "$(dirname "$0")/rex-lab.sh"
patch tree/server.lua 'host.endpoints[1]:match("^ssh://(.+)$")' host.label
# An app opens addresses; there is none here.
patch tree/actions.lua 'M.ask_app(window, "client.url.open", { url = url })' "rex.exec({ \"$lab/bin/open\", url })"
patch tree/shelves.lua 'every = 180' 'every = 2'
patch tree/shelves.lua 'every = 300' 'every = 2'
patch tree/shelves.lua 'every = 60' 'every = 2'

told() { printf '%b' "$2" > "$lab/shelves/$1.new"; mv "$lab/shelves/$1.new" "$lab/shelves/$1"; }
foot_line() { screen | grep -nF -- "$1" | tail -1 | cut -d: -f1; }
says() { screen | grep -qF -- "$1"; }
unsaid() { ! says "$1"; }
click_foot() { click "$(foot_line "$1")"; }
opened() { grep -qF -- "$1" "$lab/opened"; }
notified() { grep -qF -- "$1" "$lab/notified"; }
asked() { grep -qxF -- "$1" "$lab/shelves/asked"; }
touch "$lab/opened" "$lab/notified"
now=$(date +%s)

told reviews 'mine\t1\tLive orders\thttps://github.com/example/example/pull/1\t\t\nmine\t7\tA loose one\thttps://github.com/example/example/pull/7\t\t\n'
told accounts "pickitoo.com\tin use\t\t12\t$((now + 7200))\t71\t$((now + 9000))\t90\t$((now + 10800))\n"
told gcloud 'signed-in\n'
start_servers
connect=$(new_session Connect)
orders=$(new_session Connect --shell none -c "$worktree" -- "$lab/bin/claude" --resume orders)
until_true block "$connect" tree || fail "no tree"
shown "$(block "$connect" tree)" 44 50

# Folded, the account in use alone; a click shows and asks them all.
until_true says "pickitoo.com" || fail "the account in use is not told"
numbers() { screen | grep -F pickitoo.com | grep -qE "$1"; }
until_true numbers "12% +71% +90% +in 3h" || fail "the account's numbers are wrong: $(screen | grep -F pickitoo.com)"
asked "accounts in_use" || fail "not only the account in use was asked"
click_foot "pickitoo.com"
until_true asked "accounts all" || fail "a click did not ask all the accounts"
until_true says "Accounts" || fail "a click did not show all the accounts"
# Numbers that could not be read stay the last known.
told accounts 'pickitoo.com\tin use\tcooling\t\t\t\t\t\t\n'
until_true says "pickitoo.com · coo" || fail "an account's trouble is not told"
until_true numbers "12% +71% +90%" || fail "an account's last numbers went"

# A pull request of a project's chat is not in no project; a click on one opens it.
until_true says "Pull requests in no project" || fail "a loose pull request is not told"
one_loose() { screen | grep -F "Pull requests in no project" | grep -qE " 1 "; }
until_true one_loose || fail "a chat's pull request counts as in no project"
click_foot "Pull requests in no project"
until_true says "#7 A loose one" || fail "a click did not list the loose pull requests"
click_foot "#7 A loose one"
until_true opened "example/pull/7" || fail "a click did not open the pull request"

# What is new is told once, not what was there at the start.
unsaid "to review" || fail "nothing is to review yet"
told reviews 'waiting\t9\tPlease look\thttps://github.com/example/example/pull/9\t\t\nmine\t7\tA loose one\thttps://github.com/example/example/pull/7\tfailing\t\n'
until_true says "1 to review" || fail "a review asked for is not told"
until_true says "1 failing" || fail "failing checks are not told"
until_true notified "Review requested #9 Please look" || fail "no notification of a review asked for: $(cat "$lab/notified")"
until_true notified "Checks failing #7 A loose one" || fail "no notification of failing checks"
[ "$(wc -l < "$lab/notified")" -eq 2 ] || fail "more was notified than is new: $(cat "$lab/notified")"
click_foot "Reviews"
until_true asks "#9 Please look" || fail "a click on the reviews does not offer them"
type_in $'\r'
until_true opened "example/pull/9" || fail "the review picked did not open"

# A sign-in that ran out, which a click renews; a login or a key a machine could not be given, and one it was.
told gcloud 'signed-out\n'
until_true says "Google Cloud sign-in ran out" || fail "a sign-in that ran out is not told"
until_true notified "Google Cloud sign-in ran out" || fail "no notification of a sign-in that ran out"
told gcloud 'signed-in\ndevbox\n'
click_foot "Google Cloud sign-in ran out"
until_true asked "sign_in" || fail "a click did not sign in"
until_true notified "Google Cloud is signed in again" || fail "no notification of the new sign-in"
until_true says "gcloud login not copied to devbox" || fail "a machine without the login is not told"
until_true notified "gcloud login not copied devbox" || fail "no notification of a machine without the login"
told sync "devbox\trestored\thas its atuin key in memory again\n"
until_true notified "Atuin key restored devbox" || fail "no notification of a key put back"
unsaid "Atuin sync" || fail "a key put back is told as a problem"
told sync "devbox\tkey\tits atuin key is gone from memory\n"
until_true says "devbox: its atuin key" || fail "a missing key is not told"
until_true notified "Atuin sync is broken devbox: its atuin key is gone from memory" || fail "no notification of a missing key"
told sync ''; told gcloud 'signed-in\n'
until_true unsaid "Atuin sync" || fail "a problem that went is still told"
until_true notified "Atuin sync works again" || fail "no notification that the sync works again"

if grep -q "callback failed\| failed\" error=" "$lab/here.log"; then fail "the tree raised an error"; fi
echo ok
