#!/usr/bin/env bash
# Tests for pr_watch.sh against a fake gh that plays a list of PR snapshots.
set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # check NAME CONDITION...
	local name=$1
	shift
	if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi
}

# The fake gh: `gh pr view` prints snapshot N of $SNAPS (one JSON per line) and
# moves to the next, staying on the last; `gh api user` says "me"; `gh api` on
# the inline comments runs the --jq filter on _inline comments by someone else
# and _inline_mine by "me". FAILS=k makes the first k views fail.
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
n=$(cat "$CTR" 2>/dev/null || echo 0)
if [ "$1 $2" = "pr view" ]; then
	n=$((n + 1)); echo $n >"$CTR"
	[ "$n" -gt "${FAILS:-0}" ] || { echo "HTTP 502" >&2; exit 1; }
	total=$(wc -l <"$SNAPS")
	sed -n "$(( n - ${FAILS:-0} > total ? total : n - ${FAILS:-0} ))p" "$SNAPS"
elif [ "$1 $2" = "api user" ]; then
	echo me
elif [ "$1" = api ]; then
	total=$(wc -l <"$SNAPS"); i=$(( n - ${FAILS:-0} > total ? total : n - ${FAILS:-0} ))
	sed -n "${i}p" "$SNAPS" | jq -c '[(._inline // [])[] | {id: ., user: {login: "rabbit"}}]
		+ [range(._inline_mine // 0) | {id: (100 + .), user: {login: "me"}}]' | jq -r "${@: -1}"
fi
FAKE
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

# snap STATE HEAD CHECKS [COMMENTS] [MERGEABLE] [INLINE] [MINE] — CHECKS is a
# jq array; COMMENTS and INLINE are a count (IDs 1..n) or a JSON array of IDs;
# MINE adds that many comments, reviews and inline comments by "me"
snap() {
	jq -cn --arg s "$1" --arg h "$2" --argjson c "$3" --argjson m "${4:-0}" --arg g "${5:-MERGEABLE}" --argjson i "${6:-0}" --argjson o "${7:-0}" \
		'def ids: if type == "array" then . else [range(.)] end;
		 {state:$s, headRefOid:$h, mergeable:$g, reviewDecision:null, statusCheckRollup:$c,
		  comments:([($m|ids)[]|{id:"c\(.)", author:{login:"rabbit"}}] + [range($o)|{id:"m\(.)", author:{login:"me"}}]),
		  reviews:([range($o)|{id:"rm\(.)", author:{login:"me"}}]), _inline:($i|ids), _inline_mine:$o}'
}
seed() { # seed NAME SNAPSHOT — the state file a watch leaves after seeing SNAPSHOT
	printf '%s\n' "$2" >"$tmp/$1.seed"
	rm -f "$tmp/$1.state" "$tmp/$1.sctr"
	CTR="$tmp/$1.sctr" SNAPS="$tmp/$1.seed" "$here/pr_watch.sh" 7 --state-file "$tmp/$1.state" --interval 0 --max-hours 0 >/dev/null 2>&1
	[ ! -e "$tmp/$1.state.next" ] || mv "$tmp/$1.state.next" "$tmp/$1.state" # the seed's event counts as handled
}
run() { # run NAME — runs the watch on $tmp/NAME.snaps
	rm -f "$tmp/$1.ctr"
	CTR="$tmp/$1.ctr" SNAPS="$tmp/$1.snaps" "$here/pr_watch.sh" 7 --state-file "$tmp/$1.state" --interval 0 --max-hours "${HOURS:-1}" ${PUSHED:+--pushed "$PUSHED"} ${HANDLED:+--handled} >"$tmp/$1.out" 2>&1
}
pend='[{"name":"test","status":"IN_PROGRESS","conclusion":null},{"name":"lint","status":"QUEUED","conclusion":null}]'
lintok='[{"name":"test","status":"IN_PROGRESS","conclusion":null},{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"}]'
green='[{"name":"test","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"}]'
testred='[{"name":"test","status":"COMPLETED","conclusion":"FAILURE"},{"name":"lint","status":"QUEUED","conclusion":null}]'

# a first watch: checks that pass while others run don't wake it; all done does
{ snap OPEN a "$pend"; snap OPEN a "$lintok"; snap OPEN a "$lintok"; snap OPEN a "$green"; } >"$tmp/a.snaps"
run a; rc=$?
check "exit 0 when every check has finished" [ $rc = 0 ]
check "no wake while a check still runs" [ "$(cat "$tmp/a.ctr")" = 4 ]
check "the summary names the checks" grep -q 'checks: \[\] -> \["lint:SUCCESS","test:SUCCESS"\]' "$tmp/a.out"
check "the event waits in .next" grep -q 'lint:SUCCESS' "$tmp/a.state.next"
check "the state file holds only what was handled" grep -q '"checks":\[\]' "$tmp/a.state"

# an event isn't handled until Claude says so: a watch started again without
# --handled (a closed session) reports it again; with --handled it doesn't
cp "$tmp/a.snaps" "$tmp/a2.snaps"; cp "$tmp/a.state" "$tmp/a2.state"; cp "$tmp/a.state.next" "$tmp/a2.state.next"
snap OPEN a "$green" >"$tmp/a2.snaps"
run a2; rc=$?
check "an unhandled event is reported again" [ $rc = 0 ]
cp "$tmp/a.state" "$tmp/a3.state"; cp "$tmp/a.state.next" "$tmp/a3.state.next"
snap OPEN a "$green" >"$tmp/a3.snaps"
HANDLED=1 HOURS=0 run a3; rc=$?
check "a handled event isn't reported again" [ $rc = 4 ]
cp "$tmp/a.state" "$tmp/a4.state"; cp "$tmp/a.state.next" "$tmp/a4.state.next"
{ snap OPEN a "$green"; snap OPEN a "$green" 1; } >"$tmp/a4.snaps"
HANDLED=1 run a4
check "a comment that came while Claude worked still wakes it" grep -q 'comments: \[\] -> \["c0"\]' "$tmp/a4.out"

# results and a conflict already there when the first watch starts are events
snap OPEN a "$testred" >"$tmp/p.snaps"
run p; rc=$?
check "a failure from before the watch wakes it" [ $rc = 0 ]
check "after one look" [ "$(cat "$tmp/p.ctr")" = 2 ]
snap OPEN a "$green" 0 CONFLICTING >"$tmp/q.snaps"
run q; check "a conflict from before the watch wakes it" grep -q 'CONFLICTING' "$tmp/q.out"
snap OPEN a '[]' >"$tmp/r.snaps"
HOURS=0 run r; rc=$?
check "no checks at all is not an event" [ $rc = 4 ]

# a failure wakes at once, while other checks still run
{ snap OPEN a "$pend"; snap OPEN a "$testred"; } >"$tmp/b.snaps"
run b; rc=$?
check "exit 0 on a failed check" [ $rc = 0 ]
check "the summary names the failed check" grep -q 'failed: \[\] -> \["test"\]' "$tmp/b.out"

# new comments and inline comments wake it; the gh user's own don't
seed c "$(snap OPEN a "$green")"
snap OPEN a "$green" 1 >"$tmp/c.snaps"
run c; check "a new comment wakes" grep -q 'comments: \[\] -> \["c0"\]' "$tmp/c.out"
seed d "$(snap OPEN a "$green")"
snap OPEN a "$green" 0 MERGEABLE 2 >"$tmp/d.snaps"
run d; check "a new inline comment wakes" grep -q 'inline: \[\] -> \[0,1\]' "$tmp/d.out"
seed s "$(snap OPEN a "$green")"
snap OPEN a "$green" 0 MERGEABLE 0 3 >"$tmp/s.snaps"
HOURS=0 run s; rc=$?
check "the gh user's own comments and replies don't wake" [ $rc = 4 ]

# a delete plus an add inside one poll keeps the count but changes the IDs
seed x "$(snap OPEN a "$green" '[1,2]' MERGEABLE '[5,6]')"
snap OPEN a "$green" '[1,3]' MERGEABLE '[5,7]' >"$tmp/x.snaps"
run x; rc=$?
check "a deleted plus a new comment wakes" [ $rc = 0 ]
check "the summary shows the changed comment IDs" grep -q 'comments: \["c1","c2"\] -> \["c1","c3"\]' "$tmp/x.out"
check "a deleted plus a new inline comment wakes" grep -q 'inline: \[5,6\] -> \[5,7\]' "$tmp/x.out"

# a state file from before the IDs (numeric counts) doesn't crash: it wakes
# once, then the new state replaces it
seed y "$(snap OPEN a "$green")"
printf '%s\n' '{"state":"OPEN","head":"a","mergeable":"MERGEABLE","review":"","checks":["lint:SUCCESS","test:SUCCESS"],"failed":[],"comments":2,"reviews":1,"inline":3}' >"$tmp/y.state"
snap OPEN a "$green" 2 MERGEABLE 3 >"$tmp/y.snaps"
run y; rc=$?
check "an old numeric state file wakes once without crashing" [ $rc = 0 ]
check "the summary shows the old count and the new IDs" grep -q 'comments: 2 -> \["c0","c1"\]' "$tmp/y.out"
HANDLED=1 HOURS=0 run y; rc=$?
check "after --handled the old-format state is gone and it stays quiet" [ $rc = 4 ]
check "the state file now holds ID lists" grep -q '"comments":\["c0","c1"\]' "$tmp/y.state"

# UNKNOWN mergeability is not an event; a conflict is
seed e "$(snap OPEN a "$green")"
{ snap OPEN a "$green" 0 UNKNOWN; snap OPEN a "$green" 0 CONFLICTING; } >"$tmp/e.snaps"
run e
check "UNKNOWN mergeability doesn't wake" [ "$(cat "$tmp/e.ctr")" = 2 ]
check "a conflict wakes" grep -q 'mergeable: "MERGEABLE" -> "CONFLICTING"' "$tmp/e.out"

# a check that starts after a finished baseline is not an event; a rerun that
# ends the same is not one either
seed m "$(snap OPEN a "$green")"
{ snap OPEN a "$pend"; snap OPEN a "$green"; } >"$tmp/m.snaps"
HOURS=0 run m; rc=$?
check "a rerun that starts and ends green doesn't wake" [ $rc = 4 ]

# a teammate's new head doesn't inherit the old head's results: when its checks
# end the same, that is still an event
seed w "$(snap OPEN a "$green")"
snap OPEN b "$pend" >"$tmp/w.snaps"
run w
check "a new head wakes it" grep -q 'head: "a" -> "b"' "$tmp/w.out"
check "its running checks start from nothing" grep -q 'checks: \["lint:SUCCESS","test:SUCCESS"\] -> \[\]' "$tmp/w.out"
{ snap OPEN b "$pend"; snap OPEN b "$green"; } >"$tmp/w.snaps"
HANDLED=1 run w
check "the new head's results wake it, even the same as the old head's" grep -q 'checks: \[\] -> \["lint:SUCCESS","test:SUCCESS"\]' "$tmp/w.out"

# a merged PR ends the watch with exit 3; no change before the deadline, exit 4
{ snap OPEN a "$pend"; snap MERGED a "$green"; } >"$tmp/f.snaps"
run f; rc=$?
check "exit 3 when the PR is merged" [ $rc = 3 ]
seed g "$(snap OPEN a "$green")"
snap OPEN a "$green" >"$tmp/g.snaps"
HOURS=0 run g; rc=$?
check "exit 4 when time is up" [ $rc = 4 ]

# a new watch starts from the state file, so a change since the last watch
# wakes it at once
seed i "$(snap OPEN a "$green")"
snap OPEN b "$green" >"$tmp/i.snaps"
run i; rc=$?
check "a new head since the last watch wakes at once" [ $rc = 0 ]
check "after one look" [ "$(cat "$tmp/i.ctr")" = 1 ]

# --pushed accepts the head Claude pushed, and keeps everything else: a comment
# that came while Claude worked still wakes it, and so does a later push
seed j "$(snap OPEN a "$green")"
snap OPEN b '[]' >"$tmp/j.snaps"
PUSHED=b HOURS=0 run j; rc=$?
check "--pushed doesn't wake on the head Claude pushed" [ $rc = 4 ]
seed t "$(snap OPEN a "$green")"
snap OPEN b '[]' 1 >"$tmp/t.snaps"
PUSHED=b run t
check "--pushed keeps a comment that came meanwhile" grep -q 'comments: \[\] -> \["c0"\]' "$tmp/t.out"
seed u "$(snap OPEN a "$green")"
snap OPEN c '[]' >"$tmp/u.snaps"
PUSHED=b run u
check "--pushed still wakes on someone else's later push" grep -q 'head: "b" -> "c"' "$tmp/u.out"
seed v "$(snap OPEN a "$green")"
{ snap OPEN b '[]'; snap OPEN b "$pend"; snap OPEN b "$green"; } >"$tmp/v.snaps"
PUSHED=b run v
check "--pushed: the new head's results wake it" grep -q 'checks: \[\] -> \["lint:SUCCESS","test:SUCCESS"\]' "$tmp/v.out"

# gh failures are retried, then give up with exit 2
seed k "$(snap OPEN a "$green")"
snap OPEN a "$green" 1 >"$tmp/k.snaps"
FAILS=3 run k; rc=$?
check "rides out a few gh failures" [ $rc = 0 ]
seed l "$(snap OPEN a "$green")"
FAILS=99 run l; rc=$?
check "exit 2 after 10 gh failures in a row" [ $rc = 2 ]

# a failing gh api is retried, not read as zero inline comments
seed o "$(snap OPEN a "$green" 0 MERGEABLE 2)"
mv "$tmp/bin/gh" "$tmp/bin/gh.real"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
if [ "$1" = api ] && [ "$2" != user ] && [ ! -e "$APIOK" ]; then touch "$APIOK"; echo "HTTP 502" >&2; exit 1; fi
exec "$(dirname "$0")/gh.real" "$@"
FAKE
chmod +x "$tmp/bin/gh"
snap OPEN a "$green" 0 MERGEABLE 2 >"$tmp/o.snaps"
APIOK="$tmp/o.apiok" HOURS=0 run o; rc=$?
check "a failing gh api is retried" [ $rc = 4 ]
mv "$tmp/bin/gh.real" "$tmp/bin/gh"

# bad usage exits 64 at once, never loops
for args in "7" "7 --state-file" "7 --state-file $tmp/x --interval" "7 --state-file $tmp/x --interval 1m" "x --state-file $tmp/x" "7 --state-file $tmp/x --pushed main"; do
	# shellcheck disable=SC2086
	timeout 5 "$here/pr_watch.sh" $args >/dev/null 2>&1; rc=$?
	check "exit 64 for: $args" [ $rc = 64 ]
done

echo "$fails failure(s)"
[ "$fails" = 0 ]
