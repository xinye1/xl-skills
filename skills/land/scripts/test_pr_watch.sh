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
# moves to the next, staying on the last; `gh api` prints the current
# snapshot's _inline count as that many ids. FAILS=k makes the first k views fail.
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
n=$(cat "$CTR" 2>/dev/null || echo 0)
if [ "$1 $2" = "pr view" ]; then
	n=$((n + 1)); echo $n >"$CTR"
	[ "$n" -gt "${FAILS:-0}" ] || { echo "HTTP 502" >&2; exit 1; }
	total=$(wc -l <"$SNAPS")
	sed -n "$(( n - ${FAILS:-0} > total ? total : n - ${FAILS:-0} ))p" "$SNAPS"
elif [ "$1" = api ]; then
	total=$(wc -l <"$SNAPS"); i=$(( n - ${FAILS:-0} > total ? total : n - ${FAILS:-0} ))
	k=$(sed -n "${i}p" "$SNAPS" | jq '._inline // 0')
	for _ in $(seq 1 "$k"); do echo 1; done
fi
FAKE
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH"

# snap STATE HEAD CHECKS [COMMENTS] [MERGEABLE] [INLINE] — CHECKS is a jq array
snap() {
	jq -cn --arg s "$1" --arg h "$2" --argjson c "$3" --argjson m "${4:-0}" --arg g "${5:-MERGEABLE}" --argjson i "${6:-0}" \
		'{state:$s, headRefOid:$h, mergeable:$g, reviewDecision:null, statusCheckRollup:$c,
		  comments:[range($m)|{}], reviews:[], _inline:$i}'
}
run() { # run NAME — runs the watch on $tmp/NAME.snaps
	rm -f "$tmp/$1.ctr"
	CTR="$tmp/$1.ctr" SNAPS="$tmp/$1.snaps" "$here/pr_watch.sh" 7 --state-file "$tmp/$1.state" --interval 0 --max-hours "${HOURS:-1}" ${FRESH:+--fresh} >"$tmp/$1.out" 2>&1
}
pend='[{"name":"test","status":"IN_PROGRESS","conclusion":null},{"name":"lint","status":"QUEUED","conclusion":null}]'
lintok='[{"name":"test","status":"IN_PROGRESS","conclusion":null},{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"}]'
green='[{"name":"test","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"}]'
testred='[{"name":"test","status":"COMPLETED","conclusion":"FAILURE"},{"name":"lint","status":"QUEUED","conclusion":null}]'

# a check that passes while another runs is not an event; all done is one
{ snap OPEN a "$pend"; snap OPEN a "$lintok"; snap OPEN a "$lintok"; snap OPEN a "$green"; } >"$tmp/a.snaps"
run a; rc=$?
check "exit 0 when every check has finished" [ $rc = 0 ]
check "no wake while a check still runs" [ "$(cat "$tmp/a.ctr")" = 4 ]
check "the summary names the checks" grep -q 'checks: "running" -> \["lint:SUCCESS","test:SUCCESS"\]' "$tmp/a.out"
check "the state file holds the new fingerprint" grep -q 'lint:SUCCESS' "$tmp/a.state"

# a failure wakes at once, while other checks still run
{ snap OPEN a "$pend"; snap OPEN a "$testred"; } >"$tmp/b.snaps"
run b; rc=$?
check "exit 0 on a failed check" [ $rc = 0 ]
check "the summary names the failed check" grep -q 'failed: \[\] -> \["test"\]' "$tmp/b.out"

# a new comment and a new inline review comment are events
{ snap OPEN a "$green"; snap OPEN a "$green" 1; } >"$tmp/c.snaps"
run c; check "a new comment wakes" grep -q 'comments: 0 -> 1' "$tmp/c.out"
{ snap OPEN a "$green"; snap OPEN a "$green" 0 MERGEABLE 2; } >"$tmp/d.snaps"
run d; check "a new inline comment wakes" grep -q 'inline: 0 -> 2' "$tmp/d.out"

# UNKNOWN mergeability is not an event; a conflict is
{ snap OPEN a "$green"; snap OPEN a "$green" 0 UNKNOWN; snap OPEN a "$green" 0 CONFLICTING; } >"$tmp/e.snaps"
run e
check "UNKNOWN mergeability doesn't wake" [ "$(cat "$tmp/e.ctr")" = 3 ]
check "a conflict wakes" grep -q 'mergeable: "MERGEABLE" -> "CONFLICTING"' "$tmp/e.out"

# a check that starts after a finished baseline is not an event; a rerun that
# ends the same is not one either; one that ends red is
{ snap OPEN a "$green"; snap OPEN a "$pend"; snap OPEN a "$green"; } >"$tmp/m.snaps"
HOURS=0 run m; rc=$?
check "a rerun that starts and ends green doesn't wake" [ $rc = 4 ]
{ snap OPEN a '[]'; snap OPEN a "$pend"; snap OPEN a "$pend"; snap OPEN a "$green"; } >"$tmp/n.snaps"
run n; rc=$?
check "checks starting on an empty baseline don't wake" [ "$(cat "$tmp/n.ctr")" = 4 ]

# a failing gh api is retried, not read as zero inline comments
mv "$tmp/bin/gh" "$tmp/bin/gh.real"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
if [ "$1" = api ] && [ ! -e "$APIOK" ]; then touch "$APIOK"; echo "HTTP 502" >&2; exit 1; fi
exec "$(dirname "$0")/gh.real" "$@"
FAKE
chmod +x "$tmp/bin/gh"
{ snap OPEN a "$green" 0 MERGEABLE 2; snap OPEN a "$green" 0 MERGEABLE 2; } >"$tmp/o.snaps"
cp "$tmp/d.state" "$tmp/o.state"
APIOK="$tmp/o.apiok" HOURS=0 run o; rc=$?
check "a failing gh api is retried" [ $rc = 4 ]
mv "$tmp/bin/gh.real" "$tmp/bin/gh"

# a merged PR ends the watch with exit 3
{ snap OPEN a "$green"; snap MERGED a "$green"; } >"$tmp/f.snaps"
run f; rc=$?
check "exit 3 when the PR is merged" [ $rc = 3 ]

# no change before the deadline ends the watch with exit 4
snap OPEN a "$green" >"$tmp/g.snaps"
HOURS=0 run g; rc=$?
check "exit 4 when time is up" [ $rc = 4 ]

# a second watch starts from the state file, so an event between two watches
# is not lost; --fresh starts from the PR as it is now
snap OPEN b "$green" >"$tmp/i.snaps"
cp "$tmp/g.state" "$tmp/i.state"
run i; rc=$?
check "a change since the last watch wakes at once" [ $rc = 0 ]
check "after one look" [ "$(cat "$tmp/i.ctr")" = 1 ]
cp "$tmp/g.state" "$tmp/j.state"; snap OPEN b "$green" >"$tmp/j.snaps"
FRESH=1 HOURS=0 run j; rc=$?
check "--fresh doesn't wake on the head you just pushed" [ $rc = 4 ]

# gh failures are retried, then give up with exit 2
{ snap OPEN a "$green"; snap OPEN a "$green" 1; } >"$tmp/k.snaps"
FAILS=3 run k; rc=$?
check "rides out a few gh failures" [ $rc = 0 ]
snap OPEN a "$green" >"$tmp/l.snaps"
FAILS=99 run l; rc=$?
check "exit 2 after 10 gh failures in a row" [ $rc = 2 ]

# bad usage
"$here/pr_watch.sh" 7 >/dev/null 2>&1; rc=$?
check "exit 64 with no state file" [ $rc = 64 ]

echo "$fails failure(s)"
[ "$fails" = 0 ]
