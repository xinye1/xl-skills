#!/usr/bin/env bash
# pr_watch.sh — wait until something on a GitHub PR changes, then exit.
#
# land runs this in the background after the push (Step 6), so the session
# needs no model turn while it waits. Each exit wakes Claude once.
#
#   pr_watch.sh <pr> --state-file <file> [--handled | --pushed SHA] [--interval SEC] [--max-hours H]
#
# A wake event is one of: a check fails; every check has finished and the set
# of results differs; the set of comments, reviews or inline review
# comments from anyone but the gh user changes, by ID, so a deleted comment plus a new one
# in one poll still counts (land's own replies don't wake it); a new head commit;
# a merge conflict starts or ends; the review decision changes.
# A check that starts, or passes while others still run, is not an event:
# that saves a model turn per check. A failure wakes at once, and the rest of
# the results wake once, when the last check finishes.
#
# The state file keeps the fingerprint of what Claude has handled. An event is
# written to <file>.next, and becomes the state only when Claude starts the
# watch again with --handled (it dealt with the event) or --pushed SHA (it
# dealt with it and pushed SHA, the full 40-character SHA: the watch accepts that head, and its checks
# start from nothing). A watch started with neither, as after a closed
# session, reports an unhandled event again at once. Events that come while
# Claude works are not lost either: they differ from <file>.next too.
# With no state file, the PR as it is now is the baseline, except that its
# checks start from nothing and it counts as mergeable: check results and a
# conflict that are already there wake the watch at once.
#
# Exit codes: 0 an event (a summary is printed), 3 the PR was merged or closed,
# 4 --max-hours passed with no event, 2 gh failed 10 times in a row, 64 bad
# usage or no jq.
set -u -o pipefail

usage() { echo "usage: pr_watch.sh <pr> --state-file <file> [--handled | --pushed SHA] [--interval SEC] [--max-hours H]" >&2; exit 64; }
number() { case $1 in '' | *[!0-9]*) usage ;; esac; }

pr="" state_file="" pushed="" handled=0 interval=120 max_hours=168
while [ $# -gt 0 ]; do
	case $1 in
	--state-file | --pushed | --interval | --max-hours)
		[ $# -ge 2 ] || usage
		case $1 in
		--state-file) state_file=$2 ;;
		--pushed) pushed=$2 ;;
		--interval) interval=$2 ;;
		--max-hours) max_hours=$2 ;;
		esac
		shift 2 ;;
	--handled) handled=1; shift ;;
	-*) usage ;;
	*) [ -z "$pr" ] || usage; pr=$1; shift ;;
	esac
done
[ -n "$state_file" ] || usage
number "$pr"; number "$interval"; number "$max_hours"
case $pushed in *[!0-9a-f]*) usage ;; esac
command -v jq >/dev/null || { echo "pr_watch: jq is required" >&2; exit 64; }
mkdir -p "$(dirname "$state_file")"

# One fingerprint of everything that can need Claude's attention.
snapshot() {
	local view inline
	view=$(gh pr view "$pr" --json state,headRefOid,mergeable,reviewDecision,statusCheckRollup,comments,reviews) || return 1
	inline=$(gh api "repos/{owner}/{repo}/pulls/$pr/comments" --paginate --jq ".[] | select(.user.login != \"$me\") | .id" | jq -sc 'sort') || return 1
	jq -c --argjson inline "$inline" --arg me "$me" '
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
			comments: [.comments[] | select(.author.login != $me) | .id] | sort,
			reviews: [.reviews[] | select(.author.login != $me) | .id] | sort,
			inline: $inline
		}' <<<"$view"
}

failures=0
me=""
until me=$(gh api user --jq .login) && [ -n "$me" ]; do
	failures=$((failures + 1))
	[ "$failures" -lt 10 ] || { echo "pr_watch: gh failed 10 times in a row" >&2; exit 2; }
	sleep "$interval"
done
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

# A state file from before comments, reviews and inline hold ID lists has
# numbers there: the first poll differs from it, wakes once, and replaces it.
# Checks start from nothing, and the PR counts as mergeable, so results and a
# conflict that are already there are events.
if [ -s "$state_file.next" ] && { [ "$handled" = 1 ] || [ -n "$pushed" ]; }; then
	mv "$state_file.next" "$state_file"
fi
new=false
if [ -s "$state_file" ]; then base=$(cat "$state_file"); else take base; new=true; fi
base=$(jq -c --arg pushed "$pushed" --argjson new "$new" '
	if $new then .checks = [] | .failed = [] | .mergeable = "MERGEABLE" else . end
	| if $pushed != "" then .head = $pushed | .checks = [] | .failed = [] else . end' <<<"$base")
printf '%s\n' "$base" >"$state_file"

deadline=$(($(date +%s) + max_hours * 3600))
while :; do
	take now
	# GitHub reports UNKNOWN while it computes mergeability: keep the last value.
	# Checks that start, or still run with none failed, are not an event either:
	# keep the last results until every check has finished. On a new head the
	# last results belong to the old head, so they start from nothing.
	now=$(jq -c --argjson b "$base" '
		(if .mergeable == "UNKNOWN" then .mergeable = $b.mergeable else . end)
		| if .checks == "running" then .checks = (if .head == $b.head then $b.checks else [] end) else . end' <<<"$now")
	state=$(jq -r .state <<<"$now")
	if [ "$state" != OPEN ]; then
		printf '%s\n' "$now" >"$state_file"
		echo "pr_watch: PR #$pr is $state"
		exit 3
	fi
	if [ "$now" != "$base" ]; then
		printf '%s\n' "$now" >"$state_file.next"
		echo "pr_watch: PR #$pr changed"
		jq -rn --argjson b "$base" --argjson n "$now" '
			$n | keys[] as $k | select($b[$k] != $n[$k])
			| "  \($k): \($b[$k] | tojson) -> \($n[$k] | tojson)"'
		exit 0
	fi
	[ "$(date +%s)" -lt "$deadline" ] || { echo "pr_watch: no change on PR #$pr in $max_hours h"; exit 4; }
	sleep "$interval"
done
