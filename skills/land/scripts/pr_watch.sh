#!/usr/bin/env bash
# pr_watch.sh — wait until something on a GitHub PR changes, then exit.
#
# land runs this in the background after the push (Step 6), so the session
# needs no model turn while it waits. Each exit wakes Claude once.
#
#   pr_watch.sh <pr> --state-file <file> [--fresh] [--interval SEC] [--max-hours H]
#
# A wake event is one of: a check fails; every check has finished and the set
# of results differs; a new comment, review or inline review comment; a new
# head commit; a merge conflict starts or ends; the review decision changes.
# A check that starts, or passes while others still run, is not an event:
# that saves a model turn per check. A failure wakes at once, and the rest of
# the results wake once, when the last check finishes.
#
# The state file keeps the last fingerprint, so events that happen while Claude
# handles the previous one are not lost when it starts the watch again.
# --fresh takes a new baseline instead: use it after your own push, so the
# watch doesn't wake on the head you just pushed.
#
# Exit codes: 0 an event (a summary is printed), 3 the PR was merged or closed,
# 4 --max-hours passed with no event, 2 gh failed 10 times in a row, 64 bad
# usage or no jq. A missing or empty state file acts like --fresh.
set -u -o pipefail

usage() { echo "usage: pr_watch.sh <pr> --state-file <file> [--fresh] [--interval SEC] [--max-hours H]" >&2; exit 64; }

pr="" state_file="" fresh=0 interval=120 max_hours=168
while [ $# -gt 0 ]; do
	case $1 in
	--state-file) state_file=${2:-}; shift 2 ;;
	--fresh) fresh=1; shift ;;
	--interval) interval=${2:-}; shift 2 ;;
	--max-hours) max_hours=${2:-}; shift 2 ;;
	-*) usage ;;
	*) [ -z "$pr" ] || usage; pr=$1; shift ;;
	esac
done
[ -n "$pr" ] && [ -n "$state_file" ] || usage
case $pr$interval$max_hours in *[!0-9]*) usage ;; esac
command -v jq >/dev/null || { echo "pr_watch: jq is required" >&2; exit 64; }
mkdir -p "$(dirname "$state_file")"

# One fingerprint of everything that can need Claude's attention.
snapshot() {
	local view inline
	view=$(gh pr view "$pr" --json state,headRefOid,mergeable,reviewDecision,statusCheckRollup,comments,reviews) || return 1
	inline=$(gh api "repos/{owner}/{repo}/pulls/$pr/comments" --paginate --jq '.[].id' | wc -l) || return 1
	jq -c --argjson inline "$inline" '
		def result: (.conclusion // .state // "") | ascii_upcase;
		def done: (.status // "COMPLETED") == "COMPLETED" and result != "PENDING" and result != "EXPECTED" and result != "";
		def failed: done and (result | IN("FAILURE","ERROR","TIMED_OUT","CANCELLED","ACTION_REQUIRED","STARTUP_FAILURE"));
		(.statusCheckRollup // []) as $c
		| {
			state,
			head: .headRefOid,
			mergeable,
			review: (.reviewDecision // ""),
			checks: (if $c | any(done | not)
				then "running"
				else [$c[] | select(done) | "\(.name // .context):\(result)"] | sort end),
			failed: [$c[] | select(failed) | (.name // .context)] | sort,
			comments: (.comments | length),
			reviews: (.reviews | length),
			inline: $inline
		}' <<<"$view"
}

failures=0
take() { # take VAR — a snapshot, retrying while gh fails
	local s
	while ! s=$(snapshot); do
		failures=$((failures + 1))
		[ "$failures" -lt 10 ] || { echo "pr_watch: gh failed 10 times in a row" >&2; exit 2; }
		sleep "$interval"
	done
	failures=0
	printf -v "$1" '%s' "$s"
}

if [ "$fresh" = 1 ] || [ ! -s "$state_file" ]; then
	take base
	printf '%s\n' "$base" >"$state_file"
else
	base=$(cat "$state_file")
fi

deadline=$(($(date +%s) + max_hours * 3600))
while :; do
	take now
	# GitHub reports UNKNOWN while it computes mergeability: keep the last value.
	# Checks that start, or still run with none failed, are not an event either:
	# keep the last results until every check has finished.
	now=$(jq -c --argjson b "$base" '
		(if .mergeable == "UNKNOWN" then .mergeable = $b.mergeable else . end)
		| if .checks == "running" then .checks = $b.checks else . end' <<<"$now")
	state=$(jq -r .state <<<"$now")
	if [ "$state" != OPEN ]; then
		printf '%s\n' "$now" >"$state_file"
		echo "pr_watch: PR #$pr is $state"
		exit 3
	fi
	if [ "$now" != "$base" ]; then
		printf '%s\n' "$now" >"$state_file"
		echo "pr_watch: PR #$pr changed"
		jq -rn --argjson b "$base" --argjson n "$now" '
			$n | keys[] as $k | select($b[$k] != $n[$k])
			| "  \($k): \($b[$k] | tojson) -> \($n[$k] | tojson)"'
		exit 0
	fi
	[ "$(date +%s)" -lt "$deadline" ] || { echo "pr_watch: no change on PR #$pr in $max_hours h"; exit 4; }
	sleep "$interval"
done
