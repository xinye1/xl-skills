# Refinement log

Newest first. Each entry records what prompted the change, the evidence, what changed, what was considered and rejected, and what the pass caught along the way.

## 2026-12-26 — pstack's formal verification pair, and the verify skill used before the gate

**Trigger.** The user asked to install pstack's verification skills and make xl-skills work with them "seamlessly where applicable to maximise the quality of the code I ship at scale".

**Evidence.** pstack was already installed and pinned (0.15.46), and `create-` / `maintain-verification-skill` were already in `land` Step 3b. Four gaps remained:
- `create-formal-verification-skill` and `maintain-formal-verification-skill` were used nowhere, and the 2026-11-17 overlap report doesn't mention them.
- Step 3b accepted any `.claude/skills/verify-*/SKILL.md`. The formal generator leaves the name open, so a formal skill named `verify-…` would have satisfied the app gate without driving the app.
- The verify skill was used only at the merge, although the execution models already say that giving a subagent a way to check its own work comes before more effort or a bigger model.
- The `SessionStart` hook for pin updates was missing from `~/.claude/settings.json`, so nobody was told that upstream had moved to 0.15.51.

**What changed.**
- `land` Step 3b: a verification skill is one with a `features/` map. A diff that touches formally checked code reruns that check, and a broken property is a `FAIL`. A fresh verifier first compares the model with the changed code and updates it where they differ, whatever the change intended, because a stale model passes and proves nothing (found by CodeRabbit, round 2); if covered code changed earlier without a recheck, `maintain-formal-verification-skill` is suggested. The result goes on a `Formal:` line under `## Verification`. Step 7 needs it to pass on the current code, so a later refactor of covered code reruns it. Only the user can waive it, as with the app gate. Creating a check is offered for concurrency, retries, state machines, parsers and money or data invariants, and never blocks.
- Both execution models: subagents and the overall validation drive the repo's `verify-<app>` skill, and a missing one is raised at the start of the phase. `boil-the-ocean`'s done-check uses it too.
- `grill-into-design`: the testing section says how each behavior will be driven and states any invariant worth a formal check.
- `pstack-pin.sh`: the formal pair and `statechart` are in `DEPENDED_ON`.
- This machine, at the user's request: the hook is back, and the pin moved from `7a58391` (0.15.46) to `3f7f415` (0.15.51). That range adds two skills to type (`/pstack:reframe`, `/pstack:no-prose`) and Lean 4 proofs in `statechart`. `docs/harness/claude-code.md` didn't change.

**Considered and rejected.** Requiring a formal check to be created: it suits few changes and costs far more than a test. Counting the orchestrator's own drive as the verdict: the author checks what it meant to build. Wiring in `poteto-mode` or `principle-prove-it-works`: Step 3b and `superpowers:verification-before-completion` already do that job.

**Not exercised.** No repo on this machine has a `verify-<app>` or a formal skill yet, so these paths are checked by reading only.

## 2026-12-06 — Worktrees beside the repo, not in the scratchpad; the CodeRabbit app's rate-limited check is not CI

**Trigger.** The session that shipped PR #62 (issues #58 and #60) found two gaps in its retrospective, and the user asked for both fixes.

**Evidence.** The handover put the worktree "under the scratchpad". By `land`'s Step 8 the folder was gone and git no longer listed it, so `git worktree remove` failed with `is not a working tree`. Every commit had been pushed, so nothing was lost; uncommitted work would have been. On the same PR the CodeRabbit app's review of the last head was rate-limited, and its check ended `NEUTRAL`. Step 7 asks for "all CI checks green" and didn't say how that check counts. The CodeRabbit CLI had reviewed that head with no findings, so the PR merged.

**What changed.**
- `handover`: the "work in a worktree" guardrail (both templates) says to put the worktree beside the repo, for example `../<repo>-wt/<branch>`, never in the session's scratchpad or `/tmp`. A worktree keeps its git data in the main repo, so a repo that is itself in `/tmp` is reported to the user.
- `land` Step 7: the CodeRabbit app's `NEUTRAL` "Review rate limited" check is neither a failure nor a review. It doesn't block the merge when a clean CLI review covers the head, and it never counts as the review. After a CLI result `completed with warnings`, Step 4 still needs the app's review, so land waits and asks the app again.
- `land` Step 6: a `NEUTRAL` rate-limited app check counts as green, so the all-green event still goes to Step 7, which decides.
- `land` Step 8: when the worktree folder is already gone, `git branch -d` refuses (git still lists the branch as checked out) or `git worktree remove` says `is not a working tree`. Land first rules out a mistyped path with `git worktree list`, then runs `git worktree prune`, deletes the branch again, and tells the user the folder was gone.

**Considered and rejected.** Waiting for the app to re-review the head before merging: the CLI is the primary reviewer (Step 4), and the app's free tier rate-limits often, so the wait would hold merges for no new review.

## 2026-12-05 — `land` watches the PR itself and merges, so the user types nothing after `/land`

**Trigger.** The user asked, the same day as the rename below, for the `/steward` step to start "automatically in the workflow without manual intervention".

**Evidence.** Claude can't start `/steward`. Its instructions to the model say "Never call it yourself: only a line that the user types starts it", and the 2.1.337 binary has no setting that changes this (`isStewardOffInSettings` only turns it off). Typing the command into the terminal for the user would work around a deliberate block, so it was not considered. The hand-off also cost the user three commands per PR (`/steward +coderabbitai`, `/steward stop`, `/land`), and the review of the rename found that the watch skips git hooks and pushes behavior fixes before Step 3b.

**What changed.**
- New `scripts/pr_watch.sh`. It polls the PR with `gh` every 2 minutes (`--interval`), with no model turn, and exits on an event: a failed check, all checks finished with results that differ from the handled ones, a change in the set of comments, reviews or inline comments (by ID) from anyone but the `gh` account (land's own replies don't wake it), a new head, a conflict starting or ending, or a new review decision. A check that starts, or passes while others run, is not an event, which saves a turn per check. It keeps the last fingerprint in a state file outside the repo, so a new watch doesn't lose events that came while Claude worked. An event is written to `<state>.next` and becomes the state only when Claude restarts the watch with `--handled` or `--pushed`, so an event that a closed session left unhandled is reported again. After Claude's own push, `--pushed <full sha>` accepts that head and resets only its checks, keeping every other part of the state. With no state file, the PR as it is now is the baseline, but its checks start from nothing and it counts as mergeable, so results and a conflict that are already there wake the watch at once. Exit 3 is merged or closed, 4 is 7 days with no event (`--max-hours`), and a merged or closed PR's snapshot goes straight to the state file, 2 is `gh` failing 10 times in a row (either call), and 64 is bad arguments or no `jq`. Two changes are not events either: checks that start or still run with none failed, even after a finished baseline (a rerun), though on a new head the old head's results are dropped so the new results always wake it, and GitHub's `UNKNOWN` mergeability while it computes. `scripts/test_pr_watch.sh` tests it against a fake `gh`.
- Step 6 starts the watch with the Bash tool's `run_in_background`, tells the user in one line, and ends the turn. On each event land fixes with its own gates: hooks on, Step 4 review before the push, Step 3b for behavior changes, one commit per pass. It merges through Step 7 when the gates pass, without asking, unless the project's policy asks the author to approve each merge. In a gated repo it starts the one CI run on its own new head (the mechanism Step 6 chose: `gh pr ready --undo` then `gh pr ready`, `gh workflow run`, or the merge queue). A conflict is resolved after `git fetch origin <base>`, so the merge sees the base that GitHub compares with.
- Step 6 skips the watch when nothing is left to wait for: no CI and no required approval, or CI already green with every approval in.
- Follow-up (#58): a fix that `/steward` pushes, when the user chooses it, changes behavior before Step 3b verifies it. The user chose to accept this, because the gate is at the merge: Step 7 verifies the head before it merges (or the user's explicit go-ahead to skip it, which Step 7 accepts for any PR). Step 3b now says that land verifies its own fixes before the push and that Step 7 verifies a `/steward` push, and the `/steward` limits say why the gap is accepted. Rejected: telling the watch, in `references/steward.md`, to stop and hand back to `/land` for each behavior-changing fix. The user would type more for each fix, and the PR would wait for them, which takes away the reason to choose `/steward`.
- Follow-up (#60): the fingerprint holds the sorted IDs of other authors' comments, reviews and inline comments, not their counts, so a comment deleted and another added between two polls still wakes the watch. A state file from before the change holds numbers there: the first poll differs from it, wakes once, and the new state replaces it.
- What land does on each event: a failed check is read with `gh run view --log-failed` and fixed as in Step 3; a comment or review is checked against the diff and answered in its thread under Step 4's rules and round limit, and a redesign goes to the user; a conflict is merged; a teammate's push is fetched with `merge --ff-only` and goes through Step 4, and Step 3b for behavior; all green, or a new review decision, goes to Step 7. Exit 2 or 4 is reported and the run stops.
- The watch uses `gh`, so Azure DevOps keeps the inline wait. The inline wait is now for Azure DevOps, or a user who asks for no background watch; a release and a short CI use the background watch.
- Step 9 reports `watching` in the Merge column while the watch runs.
- If the session closes, the watch stops, and `/land` resumes from the state file.
- A release PR is watched, but its fixes go through their own PR into the release source.
- `/steward` becomes an option the user can type in place of land's watch. Its limits (hooks skipped, behavior fixes pushed before Step 3b, no merge, no release PRs, no push-blocking hooks) are listed where it is offered, and Step 7's "Coming back from `/steward`" still applies, except that Step 6 starts no watch of its own for that PR. The built-in commands table and the description say the same. The hand-off line now says "when CI is green and every required approval is in" (issue #59).
- Step 7 stops land's own watch before the merge, and skips the hook re-run and the extra review for its commits, which already had both.
- A conflict is resolved by merging the base into the branch, not by a rebase, because a force-push rewrites the commits that review and verification covered.

**Considered and rejected.**
- *Keep `/steward` as the default and accept the three commands.* The user asked for none.
- *Drive the terminal to type `/steward`.* It works around a block that Claude Code sets on purpose.
- *A loop of `gh pr checks --watch` in the foreground.* It holds the turn, and it sees checks only, not comments or conflicts.
- *Wake on every check change.* A suite of 10 checks would cost 10 model turns for one green result.

## 2026-12-05 — `ship` becomes `land`, and hands the post-push wait to the built-in `/steward`

**Trigger.** Claude Code 2.1.330 added a built-in `/ship` and `/steward`, and reserved the skill names `ship`, `ship-local` and `steward`. From then on Claude Code did not load this repo's `skills/ship`, and typing `/ship` started the built-in.

**Evidence.** The official docs (`code.claude.com/docs/en/ship-command.md`, `ship-command-troubleshooting.md`, `skills.md`) and the prompt text in the 2.1.337 binary. The built-in `/ship` commits, pushes and opens a PR on GitHub only, reviews with one `/code-review` at `high` effort, and then starts `/steward`. `/steward` is a local watch of up to 7 days. Claude Code checks the remote every 2 minutes with no model turn, and wakes Claude only for a red or green check, a conflict, a comment or another person's push. It fixes those under strict limits, never merges, and reads `.claude/skills/steward/SKILL.md` as repo instructions. Only the user can start either command.

**What changed.**

- `skills/ship` → `skills/land`. Every live reference changed with it: the other skills, `README.md`, `docs/upstream.md` and `pstack-pin.sh`. The dated entries in this log, the reports and the INDEX keep `ship`, because they record history. The policy names (`ship-policy`, `docs/ship-policy.md`) keep `ship`, so existing project policies still apply.
- Step 6 opens the merge gate as before, then tells the user to type `/steward +coderabbitai`, and later `/steward stop` and `/land` to merge. The inline `gh pr checks --watch` loop stays for Azure DevOps, a short CI, or a user who wants no watch.
- Step 7 starts with what changes after a watch. The watch's code commits go back through review, and through verification when they change behavior. In a pre-merge-gated repo, checks from before the watch's pushes don't count, so the gate opens again for one run on the head.
- New `references/steward.md`: an instruction file for the watch that carries land's review rules (check before acting, no performative agreement, three rounds, one push per pass), and that names behavior-bearing commits for `/land` to check again. Step 6 offers to add it to a repo as its own commit, best before Step 5's push so that review covers it, and never adds it unasked, because the watch's limits forbid it to edit `.claude/` and the file changes how the watch acts.
- Step 7 asks the user to type `/steward stop` before the merge when a watch is still on. The watch blocks merges, and a push from it could land between the last check and the merge.
- The hand-off line has `+coderabbitai`, because the watch ignores the CodeRabbit app's comments by default. Land leaves the flag off in a repo with no CodeRabbit app.
- On Azure DevOps, `/steward` can read checks and comments but can't reply, so land keeps the inline wait there.
- The watch skips the repo's git hooks (its prompt says so). Step 7 runs the hooks' checks on the head before the merge, for each installed stage (`pre-commit run` runs only the `pre-commit` stage unless given `--hook-stage`), so land's "never skip hooks" Rule still holds for what merges.
- A release PR (state R) is never handed to the watch. The watch commits fixes straight to the release source, and a fix there must go through its own PR. A release uses the inline wait.
- In a pre-merge-gated repo the watch can't start a CI run on its own fix push, so the PR never turns green while it watches. Step 6 tells the user to come back to `/land` after the watch's first fix push, and Step 7 starts the run.
- `/steward` doesn't start in plan mode, bypass mode, a background session, with Remote Control on, or on native Windows. Then Step 6 falls back to the inline wait.
- Step 6's "No CI" case goes to Step 7 "unless reviewers must still approve". Before, it went straight to the merge; now a PR that waits for a human approver can be handed to the watch.
- Step 9 reports `handed to /steward` in the Merge column for a run that stopped at Step 6.
- Land hands a PR to the watch once. Under the default policy no person approves, so a PR that comes back from the watch classifies as B, not B4. Step 4 then reviews only the new commits, and Step 6 goes on to Step 7 rather than handing off again.
- A repo with a hook that must stop a push, such as a secret scan in `pre-push`, uses the inline wait. The watch skips hooks, and a check in Step 7 comes after the push.
- A `SessionStart` hook added before the rename still names `skills/ship/scripts/pstack-pin.sh` and fails. Step 3b's pstack check offers to change `ship` to `land` in it, and the README's hook section tells users who set the hook up by hand to edit it.
- The description gains the triggers `/land`, "land it", "land the PR" and "merge it", and a sentence saying that the built-in `/ship` and `/steward` are separate commands that only the user can type. Step 0's "Why this matters" note adds that `/land` can resume a PR after a `/steward` watch.
- If a repo hook can't run in Step 7 (one that needs the commit while git makes it), Step 6 uses the inline wait instead of the watch.
- Step 7 says how to run CI again on a ready PR: `gh pr ready --undo` then `gh pr ready`, or `gh workflow run`, or the merge queue. `gh pr ready` alone does nothing on a PR that is already ready.
- `references/steward.md` tells the watch to run the project's fast checks (tests and lint) before each push, so that a fix doesn't spend a CI run to find a failure that a local check finds.
- A new table, "Claude Code's built-in commands", says how land relates to `/steward`, `/ship` and `/code-review`. A user who types `/ship` skips land's gates. If they then run `/land`, Step 0 resumes the PR, and Step 7 holds the merge until the gates are met.

**Considered and rejected.**

- *Keep the name `ship` and set `CLAUDE_CODE_DISABLE_SHIP=1`.* This takes the fewest changes, but the variable also turns off `/steward`. The unattended, event-driven watch is the one stage land did not have.
- *Change to the built-in only.* That loses the independent reviewer (the built-in reviewer is a same-model `/code-review`, which Step 4 calls a degraded gate), the verification gate, the docs gate, the project policy, Azure DevOps PRs and the merge.
- *Run land's CodeRabbit CLI review inside the watch.* The watch's limits refuse other skills and most commands, so review stays before the push and again at Step 7.

## 2026-11-21 — `ship` works on Azure DevOps and reads a project's shipping policy

**Trigger.** The Concord delivery kit stopped copying these skills and now installs this repository as a plugin at a pinned commit (delivery-guardrail D15). Its own `ship` stayed, because this one couldn't be used there. The owner, 2026-11-21: "use the original ship skill from xl-skills like any other skills from that source, resolve any issues there may be". Asked how, between teaching this skill, an overlay in the kit, or keeping the kit's own, the owner chose "Teach xl-skills ship (Recommended)": "A PR in xl-skills: ship detects the host (GitHub or Azure DevOps) with an Azure DevOps commands reference, and reads a project's shipping policy when one exists. The kit then deletes guardrail:ship, keeps only a short Concord policy" (delivery-guardrail D16).

**The evidence.** `ship` here (362 lines at `2f4ec03`) was read against the kit's (525 lines). They differ in two separable ways:

- **The host.** Every command is `gh`: PR state from `reviewDecision` and `statusCheckRollup`, CI coupling read from `.github/workflows`, a draft PR as the merge gate, `--body-file`, `--match-head-commit`. On Azure DevOps a description is refused over 4,000 characters, reviews are comment threads, a vote isn't tied to a commit, the PR's `lastMergeSourceCommit` lags a push, and CI is a branch policy. The kit's sessions found each of these the hard way (its refinement log, K44, K47, K50).
- **The team's rules.** The author is asked to approve before a merge; the review gate is a fixed ladder; a release into `main` and its revert have their own reviewers; verification can never be skipped; every commit names a work item. None of that is about Azure DevOps, and none of it belongs in a general skill.

**What changed.**

- `ship` gains "Before Step 0: the host, and the project's shipping policy". It names the host from the remote and, on Azure DevOps, reads the new `references/azure-devops.md`. It then looks for a policy: a plugin's `ship-policy` skill, `docs/ship-policy.md`, or a "Shipping policy" section in `CLAUDE.md`. The policy wins where it differs and can't be waived from inside a session.
- `references/azure-devops.md` (new): each step's `az` commands and the host's differences, with the organisation, project and repository taken from the remote. Its last section is for `review-focus`.
- Step 3b's set-up check accepts pstack from any marketplace (`pstack@…`), and leaves the install and pin alone when the policy says the project supplies pstack. Before, it would have added a second pstack, pinned in the user's settings, beside the one a project installs.
- The release rule says a project's policy governs a release or a revert, and that Steps 4 to 7 must not be used for one: Step 7's `--delete-branch` would delete the base branch.
- `review-focus` points to the Azure DevOps commands and to a policy's readiness rule.
- `docs/upstream.md`: the kit installs these skills rather than copying them, and what that asks of changes here.

**Considered and rejected.**

- *An overlay in the kit that replaces most steps.* No change here, but Claude would reconcile two long documents on the push and merge path, with the second overriding nearly all of the first.
- *Keeping the kit's own `ship`.* Two `ship` skills in one session, one of them refused by a permission rule, and every improvement here ported by hand: what the kit's redesign set out to end.
- *A host abstraction with placeholders in `SKILL.md`* (`<pr-create>`, `<pr-merge>`). It would make the GitHub path, the one used most, harder to read. The skill stays written in GitHub's commands, and a second host is a reference file.
- *Putting the team's rules in the Azure DevOps reference.* They would then apply to every Azure DevOps repository and to no GitHub one, and they are about neither.

**Then: a default policy (2026-11-22).** Reviewing the draft PR, the owner asked: "add to the design use a default policy if no existing one in the list". The lookup gains a fourth and last entry, `references/default-policy.md`, used when none of the three is found. It is written in the shape a project's policy takes (who approves, which reviewers gate a push, which gates may be skipped, conventions, how a release reaches `main`, how work is tracked), so it doubles as the template a project copies. Each line states a default the skill already applied, with the step it comes from; no rule is new. The waiver rule now separates the two: a project's policy can't be waived in a session, while the default can be directed otherwise wherever the skill allows, so a personal repository is no stricter than before. Step 0's announcement names it ("GitHub, with the default policy"). One line makes explicit what the release rule implied: under the default policy a release is the separate `ship` run through the same steps, and its Step 7 merges without `--delete-branch`. The Rules now say so too. The docs-to-code check on this change (2026-11-22) also found three things undocumented or uneven, now closed: the skill's description line names both hosts and adds the triggers "open a PR" and "release to main"; an unknown host makes `ship` stop and ask; and `review-focus` and the Azure DevOps reference now name `*.visualstudio.com` remotes, as `SKILL.md` already did.

**Then: the review (2026-11-22).** CodeRabbit's first round on the branch raised seven findings, all real. A release had no starting state: with the base branch clean, in sync and ahead of `main`, Step 0 chose "nothing to ship". Step 0 gains state R, entered when the user asks for a release, and State D now skips the base branch, which Step 8 would otherwise have deleted after a release merged; Step 8 doesn't run for a release. Finding a pstack skill's folder picked the first `pstack@` in sort order, so with two installed it could read cursor-plugins' copy rather than the project's: the snippet now takes the marketplace the policy names, and keeps the old lookup otherwise (run against scratch homes with one, the other, both and none). On Azure DevOps a work item is required only when there is one or the policy requires it, as the default policy already said; a later thread that changes the docs table or change map says it replaces the first; a PR from a fork makes `review-focus` stop and ask rather than fetch a same-named branch; and the reviewer fetches and compares the head right before voting. The last, binding completion to the checked commit, is only partly fixed. `az repos pr update` sends the PR's own `lastMergeSourceCommit` (read in the CLI extension's source), and Microsoft's REST reference doesn't say the server refuses a moved source, so the reference now says a push in the seconds before completing still goes in and has the completed PR's source commit compared afterwards.

**Then: tracking is not compulsory (2026-11-22).** The owner, on the review's work-item finding: "don't make work item compulsary for commit and PR, but if work item is missing then flag it and ask user to confirm and allow it as an exception. this is so personal or real \"agile\" ways of working is not blocked by board overhead." Step 5 now says a tracking issue is not compulsory: with none, `ship` says so, asks once, and records `Tracking: none, confirmed by the user` in the description. The Azure DevOps reference and the default policy point to it, and the description template's `Closes #<issue>` line (`references/pr-description.md`) shows the alternative. A project's policy can still make one compulsory, or say it is never needed.

**Then: review round 2 (2026-11-22).** CodeRabbit's second round raised six findings, all real and all fixed. The most serious: a plugin's `ship-policy` counted wherever its skill was listed, and a plugin installed for the user is listed in every repository on the machine. Without a scope statement, the Concord kit's `guardrail:ship-policy`, installed once per person, would have governed that person's unrelated GitHub repositories too, with its approvals, board rules and release procedure, and "a project's policy can't be waived" would have made that unescapable. With two such plugins, nothing said which one wins. A plugin's policy now counts only when the first line of its body, `Applies to: <pattern>, …`, matches the push remote written as `github.com/<owner>/<repo>` or `dev.azure.com/<org>/<project>/<repo>` (equal, or a prefix ending at a `/`, ignoring case). Otherwise `ship` says in one line that it doesn't apply and goes on down the list, and it stops to ask when more than one matches. A plugin enabled only in the repository's own settings needs the line too, so there is one rule; `docs/ship-policy.md` and `CLAUDE.md` need none. The default policy's template note and `review-focus` say the same. The kit's policy needs the line before the kit pins this commit. Four findings were in state R. It listed PRs with `--author @me`, so a teammate's release PR wasn't found. It took the release source from the remote's default branch, so with `main` as the default it compared `origin/main` with itself and found nothing to release. It didn't fetch before counting. And its diff-based gates (Step 3b's range, the docs ↔ code check, the review's `--base`) ran against the base branch, which in a release is the head, so they saw an empty diff. State R is now a short procedure under the table: the source is the branch the user names, else the base branch, and with `main` as the base `ship` asks; it fetches both, counts, finds the PR by head and base without an author filter, and runs Steps 3 to 7 with `main` as `<base>`. State D also skips a release's source, which Step 8 would otherwise have deleted where the base is `main`. The Azure DevOps reference gives the same in `az` form. Last, the pstack lookup under the default policy still took the first `pstack@` in sort order, so `pstack@aaa` beat the pinned `pstack@cursor-plugins`. It now takes `pstack@cursor-plugins` unless a marketplace is given, with no fallback: another marketplace's copy is code the pin never reviewed. Step 3b's set-up check now requires that key under the default policy (a machine with only another marketplace's pstack is asked to install the pinned one), as the `handover` and `summarise-session` skills already assumed. The snippet was run against scratch homes with only `cursor-plugins`, only another marketplace, both plus one sorting first (`aaa`), and none, each with and without a marketplace argument.

**Then: a fix during a release (2026-11-22).** Neither state R nor the Rules said what happens when review, verification, the docs ↔ code check or CI finds something during a release. Step 4's "fix, fold in" would have meant committing straight to the release's source branch, which nobody reviews before it reaches `main`. The owner approved closing the gap: a fix found during a release goes through its own PR into the source branch, never a direct commit to it, hotfix or not, and the release run then resumes from the updated source. It is a Rule, with a pointer in state R and a line in the default policy.

**Then: review round 3 (2026-11-22), the last.** CodeRabbit raised four findings; under Step 4's round-3 rule each was checked for a defect someone would hit in normal use, and all four were. Matching `Applies to:` dropped `git@` and `.git` from a GitHub SSH remote but left the `:`, so `git@github.com:acme/app.git` became `github.com:acme/app` and never matched a policy; the `:` after the host is now written as `/`. The release-fix rule said to fetch the updated source, which leaves the checked-out `<source>` (what the verifier drives) at the old commit; it now says to pull it too. Step 3b commits a generated verification skill on "this branch", which in a release is the source, so state R now sends that through its own PR into the source as well. And on Azure DevOps a build policy queued by hand (`manualQueueOnly`) never starts on its own, while the reference said a push queues it; it is now treated as pre-merge-gated, with Step 6 queuing it. Separately, the README's skill index did not say `ship` works on Azure DevOps and reads a shipping policy; it does now.

**Not tried.** Whether a draft PR on Azure DevOps holds a build-validation run back; the reference says so and tells the reader not to rely on it. The commands were run in the kit's sessions against one organisation (`acuity-dts`); the `az repos pr policy` commands for reading and re-queuing a build were checked against the CLI's help only.

## 2026-11-20 — the review loop stops after three rounds, and what it over-hardened is cut back

**Trigger.** While PR #52 waited on its fourteenth CodeRabbit run, the owner asked: "why have there be so many sessions with multiple coderabbit review rounds, some of them have as high as 8 rounds. If this is a new practice we started to use explain why, and check what the benefits have been, then check if they are worth the effort, time, token consumption etc., in fact check if these reviews and changes might have "over polished" things."

**Why the loops ran long.** The loop wasn't new. `ship` Step 4 has said "loop to `APPROVE`" since 2026-06-06, and nothing else ended it. What changed was `cr_review.sh` (2026-10-09). It queues runs across sessions and waits out rate limits, which used to end loops early. After that, another round cost only waiting. delivery-guardrail's `ship` already capped its loop (one CodeRabbit pass, then code review rerun at most twice). xl-skills, upstream of it, never had a cap.

**The evidence.** A subagent read every session transcript on this machine. It found 45 sessions (not counting #52's) with 152 completed CodeRabbit runs. The data is in the session's scratchpad (`cr_loops.json`), not kept.

- Code diffs started high and fell to zero in 4 to 7 runs (for example 12, 3, 3, 0). The first rounds were clearly worth it.
- The last two rounds of the 18 sessions with 4 or more runs had 29 findings in the sample:
  - 3 were defects a user would hit in normal use;
  - 13 were narrow edge cases, races or contrived orders of events;
  - 10 were wording or consistency;
  - 3 were caused by a fix from an earlier round of the same loop.
- Loops on skill and procedure text never settled. The pstack session went 4, 4, 3, 8, 7, 3, 1, 5. #52 went 5, 3, 2, 5, 5, 4, 3, 3, 2, 4, 3, 6, 4, 1. CodeRabbit kept asking what happens if something changes between two steps. Each fix added a step, and the new step drew the next question. It labelled almost all of these "major".
- In sessions with 4 or more runs, 40–95% of output tokens came after the first run.
- The heavier cost is skill length, paid on every load. `ship` grew from 1,678 words (April) to 3,918 (October) to 6,318 (after #52).

**The owner's ruling.** Three options were put to them: cap the loop and trim what it over-hardened, cap only, or leave it. They chose "Cap and trim (Recommended)".

**What changed.**

- **`ship` Step 4 stops after three rounds.** Rounds 1 and 2 fix every real finding. From round 3, fix only a defect someone would hit in normal use: a wrong command, a step that can't run, a gate that lets unreviewed code through, lost data, exposed credentials. A race counts only if something likely triggers it. The rest are declined in one line in the PR's `## Review`, or filed as an issue. A fourth round only checks round 3's fixes. If it still finds a normal-use defect, the user decides. The same limit applies to the fallback reviewer.
- **`ship` says when a CLI run is cached.** In #52 a plain rerun printed "No fresh detailed file review was performed" and repeated round 3's findings. A run like that isn't a review. Rerun it with `--fresh`.

**What was cut.** A fresh `opus` agent, not anchored on the author's view, audited `ship`, its PR-description reference and `pstack-pin.sh`. It looked for rules that guard against something rare here and cost more than they save. It never recommended cutting a guard against data loss, exposed credentials, merging unreviewed code, or a normal-use failure. All twelve of its cuts were taken.

- **The docs ↔ code check runs at Step 3c and at Step 7 only.** It no longer runs on every push, and `review-focus` no longer reruns it before posting unless the head, base or description moved. Both reruns were added in #52's late rounds. A later step already covers the same risk: Step 7's check, and `review-focus`'s own check.
- **`ship` text:**
  - CodeRabbit CLI version notes and the run's rationale, said three times, are now said once.
  - The `stats.json` sentence is gone.
  - The "installed but not pinned" migration is one sentence.
  - The rules for reporting a claimed number no longer restate pstack's checklists. `ship` already says not to copy pstack's text, which changes when the pin moves.
  - The PR template rule lives in the reference only.
  - In the reference: the second-run bookkeeping, "docs checked" in the verdict line, and the full-SHA explanation are shortened or gone.
- **`pstack-pin.sh`, 27 lines; its test, 58:**
  - The lock against two bumps at once is gone. A bump runs only on the user's yes, and the lock caused two bugs of its own: a trap that never released it, and a path-quoting fix.
  - So is support for a pin held as a branch or tag. Here the ref is a SHA or absent.
  - So is putting the old plugin back after a failed update. Now a rollback restores the settings entry and the marketplace, then says to run `bump` again if pstack doesn't load.
- **Kept, though a cut might be expected:**
  - Running CodeRabbit inline. A summarising subagent once turned a rate-limit abort into a false APPROVE.
  - `--match-head-commit` and the no-auto-merge rule.
  - Restoring only pstack's own settings entry, because a whole-file restore would wipe other sessions' changes.
  - Keeping settings at mode 0600, because they can hold credentials.
  - The temporary-folder clone, and the post-bump check of the installed files.

**Considered and rejected.**

- *Leaving "loop until clean".* On prose, it doesn't end.
- *A cap without the trim.* The cap stops new weight but keeps the old. Every session that loads `ship` keeps paying for rules a capped loop would never have added.
- *Cutting the docs ↔ code check entirely.* It is what makes "approve the docs, approve the PR" hold. Only its extra reruns were cut.

**Found while shipping it.** `cr_review.sh` failed on this PR's first run. The evidence folder for a new branch didn't exist yet, and the wrapper reported "the CLI failed (exit 1)" though nothing had run. Every new branch whose evidence folder doesn't exist yet hits this, a normal-use defect. The wrapper now creates the folder, and a test covers it.

**Review (CodeRabbit CLI, under the new limit).** Round 1, 1 finding, fixed: Step 7 still required `APPROVE`, so a review that stopped under the limit with only declined findings could never pass the gate. Step 7 now also accepts a review stopped under Step 4's limit with no normal-use defect open, and each declined finding listed in `## Review`. Round 2, 1 finding, declined: compare the base commit as well as its name before `review-focus` posts. The three-dot diff runs from the merge base, so the base moving forward doesn't change it. The narrow case where it does was already declined on #52 and is filed in [#51](https://github.com/xinye1/xl-skills/issues/51). The review stopped there, at two rounds.

## 2026-11-19 — the PR description is written for a reviewer who approves the docs, not the code

**Trigger.** The user, who runs a team doing agentic delivery, described how PR review works there. One developer raises a PR and another approves it. The second "is impossible … to read all the code, so they are expected to understand enough to make decisions on approval or suggesting changes." So the PR body should carry, inline or by link, the docs written during the work: "the feature description, design, intent, decisions, answer to grilling questions". Their premise: "Assuming that the code changes have been done relatively faithfully based on the documentation, approving the documentation … should imply approval of the PR itself." A second reader is an agent reviewing the PR as a whole.

**What the skills did before.**

- `ship` Step 5's body had `## Summary`, which listed what changed, and nothing on why or what was decided. PR #50's body is typical: a good change log, but a reviewer couldn't tell which calls they were being asked to approve.
- Three places where docs failed to reach the reviewer:
  - `grill-into-design` kept the grill answers only in the chat. The spec recorded decisions, but not what was asked, or where the user overrode the recommended answer.
  - The `show-me-your-work` decision log lives on the author's machine (`~/.claude/decision-logs/`), so the reviewer can never open it.
  - Nothing checked the premise. No step compared the code with the docs, so "approve the docs" never actually covered the code.

**What changed.**

- New `skills/ship/references/pr-description.md`:
  - the premise and its two conditions: the docs cover the change, and the code follows the docs;
  - sizing: trivial changes skip it, and the rule says when a change needs a doc in the repo;
  - where the docs come from, in four places: docs the branch adds or changes, docs it follows without changing, the record of a design review, and docs outside the repo. Decisions held only in the decision log or the chat are copied into the repo docs;
  - the template, with fixed headings agents can rely on: `## Why`, `## For the reviewer` (decisions ranked by cost of reversal, linked to their doc section), `## Docs`, `## Docs ↔ code`, `## Change map`, then the existing test plan and verification sections and a new `## Review` section for Step 4's outcome. `## For the reviewer` caps the decisions at about seven, then lists assumptions made without asking, what's safe to skim, and where to look if the reviewer reads code. It and `## Why` fit on one screen; if they can't, the PR is doing too much and gets split;
  - the `## Docs ↔ code` section: a verdict line (COVERED, COVERED with differences, `not run (trivial: …)`, or `skipped at the user's instruction (…)`) and three lists: where the code differs from the docs, what was done but isn't in the docs, and what the docs promise that this PR leaves for later;
  - links: at the head commit, since merging deletes the branch, with the repo path beside each for an agent;
  - the brief for the docs ↔ code check. The check runs on the default model tier (`sonnet`), or `opus` for a large diff that spans many modules. It can run alongside the Step 3b verifier.
  - Decisions are ranked by what's costliest to reverse, then by money or risk, then by behaviour users see, then by internal structure, as in `review-focus`.
  - The docs section also links the `adversarial-review` log beside a spec. Docs outside the repo (an issue, a wiki page) are linked, and any decision the PR depends on is written into a repo doc too, quoting the source: an agent reviewer may not be able to open them, and the checker is given repo paths only.
- `ship` gains Step 3c before the first push:
  - It sizes the change and finds the docs.
  - It stops and offers to write a doc when the change needs one and has none. Only the user's explicit word skips this, and the skip is recorded.
  - It sends a fresh subagent with the diff range and the doc paths only, never a summary. The subagent reports decisions not implemented as written, and changes the docs don't cover.
  - Every gap is resolved before review is requested: update a stale doc, fix the code, or list the difference. The check runs again on the PR as it is at each point that depends on it: every later push, right before merging, and in `review-focus` right before an approval is posted. (Until round 10 it tracked what could make a verdict stale instead; see "After round 10" below.)
- `ship` Step 5 builds the body from the template through `--body-file`. When it refreshes the body later, it keeps blocks other tools append (CodeRabbit's summary). With `--body-file`, gh no longer applies a repo's `.github/pull_request_template.md` by itself, so the sections are fitted into the template's headings.
- `ship` Step 7 needs a `COVERED` docs ↔ code verdict from a check run right before merging. If the body changes after a teammate approved, they are told what changed. The summary table gains a column, and State A2 enters through 3b and 3c.
- `grill-into-design` records each answer in the spec as it lands. The spec leads with a short intent, keeps a grill record (quoting the user where they overrode the recommendation), and has a "Changes during implementation" section, which the docs ↔ code check feeds.
- `review-focus` covers the reviewer's side. Asked to review a teammate's PR, it:
  - treats the description as the author's claims;
  - runs the docs ↔ code check itself on the PR as it is, whatever verdict the description carries, and again right before posting;
  - gives the usual numbered guide, plus where the code and the docs part ways;
  - posts the review only on the user's word;
  - offers a correctness or structure review (`/code-review`, `nuclear-code-review`) when the user wants one, rather than folding it into the guide.

**Considered and rejected.**

- *Links only, or key messages only.* The user offered either or both. Links alone: most reviewers won't click, and an agent pays a fetch per doc. Key messages alone: the description gets long, and the detail isn't kept with the code. Both, split by purpose: the decisions go in the body, and the detail stays in the linked docs.
- *Letting the PR body be the record.* A body is edited and replaced, and isn't kept with the code. Decisions are written into the repo docs, and the body points at them.
- *Folding the docs ↔ code check into the Step 3b verifier.* They check different things (running the app, and comparing text with code), and one brief doing both would do each worse. They run side by side instead.
- *Giving the checker the draft description.* That is the author's framing. A checker told the intent in other words confirms it. It gets the docs and the diff, as `adversarial-review` and `nuclear-code-review` get only committed context.
- *A new reviewer-side skill.* `review-focus` already produces exactly this guide for documents someone signs off. A PR is that document plus a check, so it was extended instead. It can be split out if the PR part grows.
- *Changing `nuclear-code-review` or `adversarial-review`.* Both already treat committed docs as context they may question, and neither should read a PR body, which is author framing.

**What the first docs ↔ code check caught (this PR, on itself).** All of the behaviour the docs described was in the skills. Six details in the skills weren't recorded in the docs:

- the check's model tier;
- the four-level ranking;
- the review-log and outside-repo links;
- re-running the check after a fix;
- the `.github/pull_request_template.md` handling;
- `review-focus` offering other reviews.

In each case the code was right and the log was out of date, the case the reference calls the common one. This entry now records them.

**What review caught (CodeRabbit CLI, round 1: 5 findings, all fixed).**

- After gaps were resolved by updating a doc, nothing checked the updated doc. The check now runs a second time on the result, and stops there. A gap still open after that goes to the user. A doc edit that changes a decision also triggers a fresh run.
- `review-focus` could run the check against whatever branch was checked out, not the PR under review. It now fetches the PR's head and base and passes both commits explicitly. `ship`'s brief does the same.
- When the description is the doc, the checker had no doc to compare with. In that case it now gets the description's `## Why` and `## For the reviewer` sections, which is the doc the reviewer approves.
- `gh pr review <pr> --approve | --request-changes` read like a shell pipe, and copying it would post an approval. It is now two separate commands.
- A code fix made in Step 3c on a resumed PR, after review and CI had run, didn't go back through them. It now does.

**Round 2 (3 findings, all fixed).**

- When the description is the doc, editing it doesn't move the head commit, so an old verdict could pass for text the checker never saw. The verdict line now says the description was the doc, and an edit that changes a decision reruns the check.
- Step 7's resume gate sent a PR back through Step 3c only for code changes. It now does the same for a decision changed in a doc.
- Gap fixes weren't committed before the second check, so it could read a working-tree doc the PR never carried. They are now committed first.

**Round 3 (2 findings, both fixed).**

- An open PR with new local commits (State A3) was pushed before Step 3c ran on them. A3 now runs Steps 3b and 3c on commits that change behaviour, structure or a documented decision, then pushes and refreshes the body.
- When the description is the doc, naming the commit couldn't show a later edit to it. The verdict line now carries a short `sha256` of the checked sections, and the merge gate compares it.

The third docs ↔ code run also caught a slip in the round-2 fix. Splitting Step 7 into bullets had tucked "tell an approving teammate what changed" inside the last bullet, so it applied to one case only. It is now its own paragraph again.

Links now use the full commit SHA: `gh browse` with a short one gives a link that can become ambiguous.

**Round 4 (5 findings, all fixed).** The first round-4 run returned only cached findings, so it was rerun with `--fresh`. Four of the five were on the reviewer's side, which earlier rounds had barely touched.

- A resumed PR could have the reviewer sections but no verdict, and none of Step 7's cases sent it through Step 3c. A missing verdict is now a case.
- A decision taken from a doc outside the repo was quoted in the description only, where the checker can't see it. It now goes into a repo doc too.
- `review-focus` checked a verdict against the head commit only. When the description is the doc, it now compares the sections hash too.
- `review-focus`'s checker could read the docs from whatever branch the reviewer had checked out. It now reads each doc at the PR's head (`git show <headRefOid>:<path>`).
- A commit landing while the user weighed the guide could be approved unseen. Before posting, `review-focus` now checks that the head and hash haven't moved.

**Round 5 (5 findings, all fixed).** All five were about something changing after a check had run.

- `review-focus` now notes, for every PR, what its guide covers: the head commit, the base branch, and a hash of the reviewer sections. Before posting it checks all three. A retargeted PR has the same head but a different diff, and an author can edit the reviewer sections without a commit. (Two findings.)
- A later commit that changes a decision in a covered doc, with no code change, now makes the verdict stale in `review-focus`, as it already did in `ship`.
- When `review-focus` runs the check on a PR whose description is the doc, it gives the checker those sections, as `ship` does.
- On a PR that's already open, the fixes Step 3c commits are pushed before the body is refreshed, and go back through review (and CI, where it runs).

**Round 6 (4 findings, all fixed), plus one from the sixth docs ↔ code check.**

- The verdict line now names the base as well as the commit. A PR retargeted to another base has a different diff on the same head. Both `ship` and `review-focus` treat a verdict with another base as stale.
- The hash `review-focus` keeps now covers every section the guide shows, `## Docs ↔ code` included. An author could otherwise edit the listed differences after the user had read them.
- When the premise is broken (reviewer sections or a doc missing), `review-focus` now says so to the user, offers a change request or a code review, and doesn't offer approval on the description alone. Before, it named the problem but went on to the guide anyway.
- A trivial PR (`Docs: none needed`) has no reviewer sections by design. `ship`'s Step 7 no longer sends it back to Step 3c for them. `review-focus` checks that the diff really is trivial, then gives a short guide to the diff itself. The docs ↔ code check caught the `review-focus` half, and CodeRabbit the `ship` half.

**Round 7 (3 findings, all fixed).** Rounds 5 to 7 each found another thing that could change between the guide and the posted review. So the rule stopped listing them:

- What `review-focus` notes is now the head, the merge base, and a hash of the author's whole description (everything above blocks other tools append). The merge base replaces the base name. It moves when the PR is retargeted, and also when the base branch takes in some of the PR's commits, which the name can't show. The whole-description hash replaces the list of sections, so a changed doc link counts too.
- A trivial PR's `Docs: none needed` stands in for a verdict at Step 7, so `ship` no longer sends it to Step 3c, which would only skip it again.
- The seventh docs ↔ code check noted that the template's verdict line didn't show the `description as the doc, sections <hash>` form. It does now.

**Round 8 (3 findings, all fixed).**

- The verdict line now records the merge base, not just the base branch's name. `ship`'s gate and `review-focus` compare it with the PR's current one. Round 7 had made the same change to what `review-focus` notes for its own guide, but not to the verdict.
- `review-focus` fetches the PR's commits in step 1, before reading docs at the head or working out the merge base. It used to fetch them only when it had to run the check itself.
- The second docs ↔ code run sees only the docs and the diff, so it reports a deliberate difference again. One already listed under "Differs from the docs" no longer counts as open.

The eighth docs ↔ code check noted that the log called `## Review` an existing section. It is new, and the log now says so.

**Round 9 (2 findings, both fixed).**

- The rerun rule watched for changed decisions only. A doc edit can change what the code promises to do with no decision in sight: "delete inactive accounts" becoming "delete all accounts". `ship`, the reference and `review-focus` now rerun the check on a changed decision or promised behaviour.
- `review-focus` accepted any verdict that was present and current, including `GAPS` or `skipped at the user's instruction`. Now only a `COVERED` verdict on the PR's current head and merge base lets it offer approval on the description alone. Anything else, it runs the check itself.

**Round 10 (4 findings, all fixed).**

- `review-focus` notes the base branch's name again, beside the merge base. Round 7 had swapped one for the other, but a PR moved between two branches with the same merge base keeps it.
- The verdict line names the docs it checked. If `## Docs` later links a doc the check didn't read, the verdict is stale in `ship` and in `review-focus`.
- When every gap the second run reports is already a listed deliberate difference, the verdict is `COVERED, with the differences below`, and the checker's own report is kept with the evidence. Round 8 had said such a gap isn't open, but not what verdict to record, so `review-focus` would have rerun the check on the `GAPS` it saw.
- With a repo PR template, the required headings stay and the template's headings are added after them. Fitting the sections into the template's headings could drop the ones `ship` and `review-focus` look for by name.

**After round 10: one rule in place of the freshness bookkeeping.** Most findings in rounds 3 and 5 to 10 were of one kind. Something about the PR changed after the check ran, and the old verdict was trusted anyway: a new commit, a retarget, a base that took in the PR's commits, an edited description, a newly linked doc, a promised behaviour reworded. Each fix added one more thing to record and compare: the merge base, a hash of the checked sections, a hash of the whole description, the docs checked. Each addition opened the next edge case. The owner was asked how to close it out, with three options: keep looping until CodeRabbit came back clean, take one more round and file the rest as a follow-up, or simplify. They chose "Simplify, then merge".

So the check now runs again on the PR as it is, right before each decision that depends on it: every push, the merge gate, and in `review-focus`, right before an approval is posted. `review-focus` no longer reads the author's verdict as evidence. It runs its own. The hashes and the merge base are gone, and the verdict line keeps the head, the base and the docs checked, as information for the reader. A run costs one short `sonnet` subagent, about 40 seconds on this PR. The lesson: when review keeps finding new ways a cached result goes stale, stop caching it. One comparison stays in `review-focus`, on purpose: before posting, it checks that the head, the base branch's name and the description are the ones the user's guide covered. Their ruling was on that text, about that diff. An edit or a retarget needs their eyes again, even when the check still passes.

**Round 11 (3 findings, all fixed).** None were about stale verdicts. All three were races: a push landing while the final check runs.

- `ship` merges with `--match-head-commit <checked-sha>`, so GitHub refuses the merge if the head moved after the check.
- `review-focus` posts the review for the commit it checked (`commit_id`, through `gh api`, since `gh pr review` can't name one). An unnamed review applies to whatever the head is by then.
- `review-focus` fetches again before its final check, so the check sees the current base.

**Round 12 (6 findings: 4 fixed, 1 declined, 1 filed).** The sixth, "recheck the base before merging", was missed when the output was first read (it was cut off). It is the same race as round 13's first finding, and is filed with those in [#51](https://github.com/xinye1/xl-skills/issues/51).

- The check runs before every push, the first included. In a repo where CI runs on push, review happens before the first push, so a review fix could reach that push unchecked.
- `review-focus` runs its final check only where step 2 ran one. For a trivial PR it rereads the diff, and a change request needs no recheck.
- `ship` no longer suggests auto-merge: a head pushed while it waits can merge without the check.
- Step 7 accepts `Docs: skipped at the user's instruction` as it stands, rather than demanding a check there are no docs for.
- Declined: recording the base commit, to notice the base branch moving while the user weighs the guide. If the base takes in some of the PR's commits, the diff only shrinks. The final check runs on the current diff, and a different result already makes `review-focus` ask again. Tracking the base commit would re-ask every time `main` moves, which is the bookkeeping the owner chose to drop after round 10.

The eleventh docs ↔ code check noted that `review-focus` never said how to get the base commit for the diff range. It now gives `git rev-parse origin/<baseRefName>`.

**Round 13 (4 findings, filed as [#51](https://github.com/xinye1/xl-skills/issues/51), not fixed here).** All four were the same race. The base or the description can change during the roughly 40 seconds the final check runs, without moving the head, so `--match-head-commit` and `commit_id` don't catch it. Reading the PR once more after the check would shrink the window to seconds, but can't close it, because GitHub has no atomic guard on a PR's base or body. Under the owner's "simplify, then merge", a race that wide doesn't hold up the merge. The issue records the trade-off.

**The owner's rulings.** Four decisions were put to the owner: blocking when a needed doc is missing, decisions inline with links for detail, extending `review-focus` rather than writing a new skill, and leaving `nuclear-code-review` and `adversarial-review` alone. Their answer: "1 keep it, 2 ok, 3 ok, 4 ok."

**Port due.** delivery-guardrail carries spin-offs of all three (`ship`, `grill-into-design`, `review-focus`), so each should adapt this for Concord: Azure DevOps PR links and `az repos pr` in place of `gh`. That is for a session in that repository.

## 2026-11-19 — pstack is pinned; a new session says what's new and asks before moving the pin

**Trigger.** The delivery-guardrail session relayed a ruling from its owner: "pinned ref, bumped by PR. the same should be for xl-skills." That contradicted what the owner had told this session directly two days earlier ("just follow any updates from the source"), so nothing was changed on the relayed ruling; it was put to the owner here. Their answer: "pstack should be pinned. when an update is available the user (I) should be prompted with "whats new" and ask if they want to run an update on the pin to get the latest. xl-skill should be automatically applied as I would have been full aware of the implication of any changes to my projects when I made them."

**Evidence that auto-update was the wrong default.** By 2026-11-19, auto-update had already moved pstack from 0.15.43 (`e1cc031`, the version PR #49 was written against) to 0.15.44 (`e58dd04`). No one had read the change. It happened to be harmless: it changed setup-pstack's default model for a reviewer seat, plus one line of the Claude Code harness doc. But the next such change could have been to `create-verification-skill`, which `ship`'s gate runs.

**How the pin works (each step tested on this machine, 2026-11-19).**

- Claude Code's settings schema says a marketplace `ref` may be a full 40-character commit SHA. It was set on the `cursor-plugins` entry, with `autoUpdate` removed.
- Changing the `ref` alone broke pstack. `claude plugin list --json` showed: "Marketplace cursor-plugins is added but ignored. Its source doesn't match its extraKnownMarketplaces entry …", and pstack failed to load. `claude plugin marketplace add cursor/plugins#<sha>` re-cloned the marketplace at the pin ("Cloning repository … (ref: e1cc031…)"). `claude plugin update pstack@cursor-plugins` then moved the plugin back from 0.15.44 to 0.15.43, which loads without errors.
- Those steps are now one command, `pstack-pin.sh bump`, so a bump can't stop halfway.

**What changed.**

- New `skills/ship/scripts/pstack-pin.sh` (`check`, `check --hook`, `bump`, `skip`), with `test_pstack_pin.sh`: 45 checks against a fake upstream and a fake `claude`, all passing.
  - The "what's new" report lists:
    - the pstack commits since the pin;
    - the skills changed, added or removed, flagging those xl-skills uses;
    - whether the harness doc changed;
    - a compare link.
  - Run against the real upstream, it took 2.5 s and found the 0.15.44 change.
- A `SessionStart` hook (matcher `startup|clear`, so a chat begun with `/clear` and `/pickup` counts) runs `check --hook`, at most once a day. It speaks only when pstack has moved: a one-line notice for the owner, and context asking Claude to explain what's new and ask whether to move the pin. Added to `~/.claude/settings.json` on this machine; the README gives the entry.
- `ship` Step 3b's set-up check installs pstack at the recorded pin through `bump` (not `autoUpdate`), and offers the hook if it's missing.
- `docs/upstream.md` records the pin ("Pinned at"), the ruling, and how the pin works; the README install section matches.
- xl-skills itself stays unpinned. `~/.claude/skills` links to this checkout, so a merged change applies at once, as the owner asked.

**What review caught (CodeRabbit CLI, before the push: 3 findings, all fixed, each with a test).**

- A failed `marketplace add` or plugin update left the new pin in settings. The settings then pointed at a commit that wasn't registered (the state that stops pstack loading), and a later `check` would say "up to date". `bump` now restores the settings and re-registers the old source, and says so plainly if that fails too.
- `bump` failed on a machine with no `~/.claude/settings.json`, which is the fresh-install case `ship` uses it for. It now starts from an empty file, while malformed JSON still fails.
- The hook's `skip` read the latest change when it ran, not the one the owner was shown. A fetch between the two could silence a newer change unseen. The hook now writes the shown commit into the `skip` command.

**Second review (8 findings: 7 fixed, 1 not applicable).**

- *A plugin update can be a no-op.* Claude Code keeps the cached files when the version string hasn't changed. So `bump` now checks the commit Claude Code recorded (`gitCommitSha` in `installed_plugins.json`) and the installed `skills/`, `docs/` and `agents/` against that commit. On this machine, before the change, the installed files matched the pin exactly, apart from Claude Code's `.in_use` marker. On a mismatch it reinstalls, and if they still don't match, it rolls back.
- *A pin held as a branch or tag was rolled back to the default branch.* The rollback now re-registers whatever `ref` was there before.
- *Two bumps at once could undo each other.* `bump` holds a machine-wide lock from reading the old state to the end. It is a `mkdir` lock, because `flock` isn't on macOS.
- *The settings file could become world-readable.* The rewrite created a 0644 file even when settings were 0600, and settings can hold credentials in `env`. The temporary file is now created 0600, and the file's own mode is kept.
- *The hook's time limit didn't cover everything.* A blob-less clone fetches file contents on demand, outside the time limit. The private clone is now a full one (about 10 MB), so the report never touches the network.
- *`timeout` isn't on stock macOS, which the README supports.* The script falls back to `gtimeout`, or runs without a limit.
- *An install from before the pin (auto-update, no `ref`) passed `ship`'s "is pstack installed" check and stayed unpinned.* `ship` now asks to pin it.
- *Not applicable:* "docs/upstream.md has no Pinned at entry". The reviewer read GitHub's `main`, not the working tree, which has it.

**Third review (7 findings: 6 fixed, 1 not applicable, the same "Pinned at" one).**

- A rollback with no previous entry ran `marketplace remove` without `--scope`, which removes the marketplace from every scope, project scope included. It now passes `--scope user`.
- An update that changed the plugin and then failed was left installed. The rollback now reinstalls from the old pin whenever the installed commit isn't the one before the bump.
- Two sessions making the first clone at once shared a `.part` folder. Each now clones into its own temporary folder, and the first rename into place wins.
- The lock now works without `flock`. The test's permission check uses Python, not GNU `stat -c`.
- Writing the lock exposed a bug of its own. The `EXIT` trap named a `local` variable, which was gone by the time the trap ran, so the lock was never released and the next bump waited ten minutes. The tests hung, which is how it was found. The trap now expands the path when it is set.

**Fourth review (3 findings, all fixed).**

- `plugin update` picks the most specific installed scope by default. It now passes `--scope user`, like the other plugin commands.
- Git's rename detection would report a renamed skill only under its new name. A dependency renamed upstream would then not show as removed. The report's diffs now use `--no-renames`.
- An update could fail after changing the files but before changing the recorded commit. The rollback now also compares the files with the old pin.

**Final review, of the commit (1 finding, fixed).** The hook matched only `startup`. A fresh chat begun with `/clear` (how `handover` and `pickup` work) sends `clear`, so a long-lived Claude Code could go days without a check. The matcher is now `startup|clear`. The daily throttle keeps that to one notice. `resume` and `compact` are left out because they continue work already in progress.

**Re-review of the commit (5 findings, all fixed).**

- The rollback copied the whole settings file back. That would discard anything another session changed in the meantime, such as the model or another plugin. `bump` now saves only the `cursor-plugins` entry, and puts back only that entry.
- That entry is saved before settings change, and a failed save stops the bump. Before, a failed backup copy didn't stop it.
- The lock's `EXIT` trap quoted a path into shell code, which a `'` in the path would break. It now reads a global variable.
- A rollback compared the files with the old pin only when the old ref was a SHA. It now compares them with the commit that was installed, whatever the ref.
- A first install that registered and then failed was left installed. The rollback now uninstalls it.

**First bump, 0.15.43 → 0.15.44.** `check` reported one upstream change. It set Gemini 4 Neon as setup-pstack's default model for one reviewer seat, and updated the matching line in `docs/harness/claude-code.md`. None of the skills xl-skills uses changed. The owner approved ("yes"), and `pstack-pin.sh bump e58dd04…` ran on this machine:
- it re-added the marketplace at that commit;
- the plugin updated 0.15.43 → 0.15.44;
- the recorded commit and the installed files matched the pin;
- `~/.claude/settings.json` kept its mode.

"Pinned at" in `docs/upstream.md` now records it.

**Second bump, 0.15.44 → 0.15.46 (2026-11-23).** `check` reported two upstream changes: `/statechart` runs on native Windows and reads TLC's `\r\n` line ends (cursor/plugins#1292), and the Gemini panel seat runs at `gemini-4-neon-xhigh` (#1284). The skills that changed were arena, poteto-mode, setup-pstack and statechart, plus `docs/harness/claude-code.md`. None of the skills xl-skills uses changed. The owner approved ("yes move pstack pin"), and `pstack-pin.sh bump 7a58391…` re-added the marketplace at that commit and updated the plugin 0.15.44 → 0.15.46. "Pinned at" in `docs/upstream.md` records it.

**Considered and rejected.**

- *Bump only through a PR, as the kit does.* The pin that takes effect is in user settings, which no repo holds. So the owner's yes runs `bump` at once, and the record in `docs/upstream.md` follows through `ship`.
- *Pinning by leaving `autoUpdate` off without a `ref`.* That freezes this machine. But a fresh install would get upstream main rather than the reviewed commit, and nothing would ever say an update exists.
- *Checking at every session start without a throttle, or in `ship` only.* The first adds a network call to every start. The second raises updates only when shipping, which may be days after they land.
- *Fetching into Claude Code's own marketplace clone.* That clone belongs to Claude Code, which re-clones it on `marketplace add`. The check keeps its own blob-less clone in `~/.cache/xl-skills/pstack-pin/`.

## 2026-11-17 — wiring in the rest of pstack where it fills a gap

**Trigger.** After PR #49, the user: "for similar skills (I assume e.g. show-me-your-work is similar to summarise-session?) then analyse pros and cons of each, plug any gaps with my own skills if beneficial, then wire in the new skills. don't blindly do so to confuse me and you when skills are invoked and/or abandon any skills that are currently working well."

**How it was judged.** Each candidate from the survey was read in full, in the installed pstack 0.15.43, beside the xl-skills skill it resembles. The pros, cons and verdicts are in [the report](../reports/2026-11-17-pstack-overlap.md). The rule that keeps invocation clear: no pstack skill gets a trigger of its own. Each one starts only from a named moment inside an xl-skills skill, or when the user types it, so a request never has two skills competing for it.

**On the user's guess.** `show-me-your-work` is not like `summarise-session`. It is a log kept *during* the work, while `summarise-session` is a retrospective written *after*. So the log was wired in to feed the retrospective, and nothing replaces it.

**What changed.**

- `handover` asks for a decision-log path for multi-phase or unattended plans (`~/.claude/decision-logs/<repo>/<plan-slug>.tsv`, outside the repo and `/tmp`). Both templates carry it. Each phase end audits the log before `summarise-session`. The from-disk check fails on an unfilled `<plan-slug>`.
- Both execution models (inlined into every handover): the orchestrator appends rows at decision points, in `show-me-your-work`'s format.
- `execute-phased-plan`: one log across a plan's phases. For a run the user won't watch, `show-me-your-work`'s end-of-run review runs on a different Claude tier from the orchestrator's (its "another vendor's model" has no Claude Code equivalent).
- `summarise-session` reads the log first for decisions. It also gains a "skill edit" candidate with `reflect`'s three filters, routed by owner: an xl-skills skill goes on a branch and through `ship`; a plugin skill is never edited and is named as an upstream issue; a rule a check could enforce goes to `correct`.
- `ship` Step 3b: a claimed measured number goes through `benchmark-checklist` or `principle-explain-the-number`. Step 4: an optional `blast-radius` offer for small diffs that touch something shared.
- `adversarial-review`: a finding a read-only command can show carries the command and its output (from `interrogate`).

**What review caught (CodeRabbit CLI, before the push: 4 findings, all fixed).**

- The report still said the decision log "must sit in a git-ignored folder". That is the PR #49 mistake again, in prose this time. It now says the log lives outside the repo.
- The number check sat inside the behavior gate, so a docs-only PR claiming a speedup skipped it. It now runs whenever a PR claims a measured number.
- "Faster or slower, with a limiter" doesn't fit a standalone eval score. A comparison and a standalone measurement now report different fields.
- A handover could name a decision log on a machine without pstack. The execution models now give the six columns as a fallback.

**Considered and rejected.**

- *Running `reflect` as written.* It copies the skill it edits into `~/.claude/skills`, which is this repo through the symlink. For a pstack skill, that is the copying the user ruled out on 2026-11-17, so its filters were taken instead.
- *Wiring `ketchup` into `status-report`.* Two skills would answer "where are we". `status-report` and `elii` already lead with the delta and the decision brief.
- *Running `interrogate`.* It is built on `arena` (several models and worktrees), and it would compete with `adversarial-review` for plans.
- *An untracked `decisions.tsv` in the work dir* (`show-me-your-work`'s default). Removing the worktree deletes it, the same lesson CodeRabbit taught on PR #49's evidence folder.
- *Wiring `sharpen`.* It is a prompt tool the user types, with no natural moment inside another skill.

## 2026-11-17 — poteto's pstack as a plugin; ship gains a verification gate

**Trigger.** The user: "there's a set of new skills we need to add, one around improving baseline linting and one about verification, following poteto's … advice." Their first answers were to copy and adapt pstack's `correct` and `create-verification-skill` ("Copy and adapt (Recommended)", "Both, one skill (Recommended)", "Generator + ship gate (Recommended)").

**Three course changes, in order.**

1. *Which repo.* Work began in the Concord delivery kit (delivery-guardrail), because the question spoke of "the kit". The user then said: "this is also being done to the concord project delivery-guardrail skills (spin-offs from this repo), so for future instances we should align both and make sure this repo updates on the skills on this level (applying all project), and the concord project one adapts changes as appropriate for the project." The kit worktree, which had no changes, was removed, and the work moved here. The rule is in [upstream.md](../upstream.md) and in Claude's project memory.
2. *Copies.* Adapted copies of both skills were drafted here, each with poteto's MIT licence. Additions were a "raise the baseline" path in `correct` (count each candidate rule's violations, turn it on, fix it, or ratchet it) and, in the generator, a Verdict section and a git-ignored evidence folder.
3. *Plugin instead.* The user, before anything was committed: "i think pstack should be directly downoaded as plugins, and my related skills such as `ship` should reference and invoke them. this way I won't need to worry about updating these skills myself, instead just follow any updates from the source." The copies were deleted. pstack was installed (`claude plugin marketplace add cursor/plugins`, `claude plugin install pstack@cursor-plugins --scope user`; version 0.15.43, commit `e1cc031`), and `"autoUpdate": true` was set on the `cursor-plugins` marketplace in `~/.claude/settings.json`.

**Why the plugin is better, and what it costs.**

- Gained: no copies to keep in step, and every upstream fix arrives on its own. That matches the user's aim.
- Lost: the "raise the baseline" detail in `correct` (upstream keeps one sentence: "If the pattern is already common, fail only when a change adds more"), and the generator's Verdict and evidence-folder sections. The parts the gate depends on now live in `ship`'s brief to the verifier, so the gate doesn't depend on the generator's wording.
- Risk: updates arrive unreviewed. The rule is to depend on a pstack skill's name and purpose, never its wording.

**How they are started.** A headless test (2026-11-17, `claude -p`) called the Skill tool on `pstack:create-verification-skill`. It refused: "cannot be used with Skill tool due to disable-model-invocation. Ask the user to run /pstack:create-verification-skill themselves". Every pstack skill but `setup-pstack` is set this way. So `ship` and `summarise-session` either have the user type `/pstack:<name>`, or, on their go-ahead, read the installed `SKILL.md` and follow it, after the plugin's Claude Code adapter. That is the route the adapter itself prescribes. The install path comes from `~/.claude/plugins/installed_plugins.json`, and the lookup command was run.

**What changed in this repo.**

- `ship` Step 3b, a verification gate before the first push. A fresh subagent that didn't write the change proves it in the real app. It uses the repo's `verify-<app>` skill. A set-up check blocks shipping when pstack or that skill is missing, until the user confirms setting it up. It returns `PASS` / `PASS+NOTES` / `FAIL`, which goes in the PR's `## Verification`. Merging (Step 7) needs a verdict that covers the head. State A2 enters through 3b, and the summary table has a Verify column. The independent-verifier rule and the verdict words are cited from pstack's Shipping playbook.
- `summarise-session` offers `/pstack:correct` when a correction repeats, instead of another memory line.
- README "Plugins these skills use"; [upstream.md](../upstream.md); `.gitignore` ignores `.worktrees/`.

**Considered and rejected.**

- *Letting ship go ahead, by hand, when the verification tooling is missing.* That was the first draft. The question was put to the user, and they ruled: "verification should become a standard step like code review, so any setup should have verify available, and if not then shipping should block and ask to confirm to install it." Their wording assumed the missing piece was pstack itself. The draft meant the repo's own `verify-<app>` skill. The ruling's principle is applied to both: shipping checks that pstack is installed on every run, and that the repo has a verify skill whenever the gate applies. Either one missing blocks and asks to set it up (install pstack, or generate the skill and commit it in this PR). The one way past is the user explicitly saying to ship without verification, recorded in the PR body as `skipped at the user's instruction`. That last escape is an inference from "ask to confirm", and the user was told so.
- *Keeping a thin own `correct` for the baseline detail.* That brings back the maintenance the user wants to drop. If upstream's one sentence proves too thin in use, the detail can come back as a separate skill that names `correct` and doesn't copy it.

**What the pass caught.**

- The ruff advice drafted for the copy was tested with ruff. `banned-api` with `msg` prints the fix in the error. The copy is gone, but the result shows upstream's "a lint whose error names the fix" works in ruff without custom code.
- Evidence inside a worktree: in a scratch repo, a git-ignored folder doesn't block `git worktree remove` and an untracked one would. The first draft put evidence in a git-ignored folder for that reason, but removing the worktree deletes the folder too, so the PR's evidence links would die. CodeRabbit caught it (below).

**What review caught (CodeRabbit CLI on PR #49: 4 findings, all fixed).**

- Evidence in a git-ignored folder inside the worktree is deleted with the worktree in Step 8. It now goes in a durable folder outside the repo (`~/verify-evidence/<repo>/<branch>/<run>/`), copied out if the repo's verify skill writes it inside.
- A changed path the verifier couldn't reach was only "reported", while Step 7 accepted `PASS+NOTES`, so an unverified path could merge. A new verdict, `INCOMPLETE`, doesn't pass Step 7. Only the user's explicit go-ahead to skip the path does, and the PR records it.
- New behavior that no feature file covers could pass undriven. The verifier now adds the missing feature file in the same PR and drives it, and never passes changed behavior it didn't drive.
- In a push-coupled repo, review (Step 4) runs before the first push, after the verdict. A behavior-changing review fix now needs re-verifying before the next push, not only before merge.

**Survey of the rest of pstack** (the user asked which other poteto skills fit their workflow). A read-only subagent read all 58 skills at `e1cc031`. Two of its claims were spot-checked: only `setup-pstack` lacks `disable-model-invocation: true`, and `unslop` rule 13 bans dashes. With pstack installed, all of them are now available by typing `/pstack:<name>`. The shortlist for wiring into these skills:

- `show-me-your-work`: a decision log for long or unattended runs, which `handover` could point at.
- `principle-explain-the-number` with `benchmark-checklist`: vetting a measured number.
- `reflect`: into `summarise-session`.
- `blast-radius`.
- `interrogate`'s "a finding survives only if a run proves it": into `adversarial-review`.
- `sharpen`.

**Still to do.** delivery-guardrail adapts this: whether the team installs pstack too, Azure DevOps commands, `guardrail:` names. A session working in that repository does it.

## 2026-11-13 — handover follows Anthropic's model-selection guidance

**Trigger.** Anthropic published ["Which Claude model should you build with? Fable, Opus, Sonnet, or Haiku"](https://claude.dev/blog/which-claude-model-should-you-build-with/) on 2026-11-09. The handover skill picks the next chat's orchestrator model and sizes its subagents, so it was checked against the post.

**Where the skill had drifted from the guidance.**

| Skill said | Guidance says | Evidence in the post |
|---|---|---|
| Default orchestrator `sonnet` | "start most work on Opus 5.5 at its default effort level, `medium`"; Sonnet 5.5 for well-scoped, spec-driven work | Task table: "Not sure yet: Opus 5.5, `medium`" |
| No effort level at all | Change effort before model; past `high`, move up a model at a lower effort instead | Opus 5.5 SWE-bench Pro: `medium` ≈ 2.5 points below `high` for ~70% of the cost; `xhigh` +1.4 points for 2.5× the cost |
| Fable "~2.5× opus", prices 1:2:4:10 (Haiku 4.5 $1 … Fable 5.1 $10) | Haiku 5.5 $0.10 (≤100K-token prompts, $0.50 above), Sonnet 5.5 $2, Opus 5.5 $4, Fable 5.2 $8 | Price table; confirmed on the pricing page on 2026-11-13 |
| `haiku` for "rote edits, boilerplate" | Small models for work "where a mistake is cheap to spot, like finding files, running tests and reading logs. Keep code edits and judgment calls on the main model." | Subagent section |
| Escalate by tier | Escalate by self-verification, then effort, then tier; or run at `low` and re-run failures at `high` | Opus 5.5 at `low` with failures re-run at `high`: ~97% for ~$0.17 a task, vs 95.3% for $0.29 at `high` throughout |
| (not covered) | The built-in Explore subagent runs on the session's model, not on Haiku | Subagent section |

**What changed.**

- `handover/SKILL.md` Step 4: the orchestrator is sized to the phase's shape. `sonnet` is for a phase whose tasks and executable exit criteria are already written down, which is also the shape Template A fits. `opus` is the default when unsure. `fable` is for major refactors, migrations, architecture planning, phases leading many subagents, long unattended runs, or when `opus` at `high` already fell short. A new effort rule: `medium` by default, `high` only on evidence, and never `xhigh` or `max` (recommend the next tier instead).
- The handover carries the effort in its frontmatter (`effort:`), header callout and receipt. The receipt always prints `/effort <level>`, and the closing line uses `claude --model … --effort …`. The from-disk check now fails on an unfilled `<recommended effort>`.
- Both execution models (`references/execution-model.md`, `references/execution-model-goal-directed.md`): current prices, `haiku` limited to read-and-report work, an escalation order (verification → effort → tier), the low-first re-run pattern, and explicit `model: haiku` for cheap exploration. The goal-directed version also notes that a lean orchestrator context matters more the bigger the model, because long runs bill mostly as cache reads.
- `pickup/SKILL.md`: lists the effort next to the model, adds `/effort` to the switch message and an effort reminder to the receipt, and treats a missing field (older handovers) as `medium`. Effort is not gated, because a chat can't reliably read its own effort level.

**Considered and rejected.**

- *Defaulting every orchestrator to `opus`.* The post's "start on Opus" is for unknown work. A phase from a written plan with explicit tasks is the spec-driven case it sends to Sonnet 5.5. So the rule keys on the phase's shape, and `opus` is the default only when that shape is unclear.
- *Sending Sonnet 5.5 the goal-directed Template B.* Nothing in the post says Sonnet 5.5 plans better without a procedure. Its advice to write "precisely enough for the most literal model" points the other way, so Template A stays.
- *Gating `/pickup` on effort as it gates on model.* The chat can't read its own effort reliably, so a gate would guess. The receipt shows it instead. Review then suggested that `/pickup` end its turn after the reminder until the user confirms effort. Rejected: that adds a turn to every hop, including the normal path where the handover receipt already had the user run `/effort` before `/pickup`, or start with `claude --effort`. The pickup reminder is the third safety net, not the first.

**What review caught (CodeRabbit CLI on PR #47).**

- The first draft printed `/effort` only for non-`medium` handovers, on the theory that `medium` is Claude Code's default. But `/effort` is saved per model (`modelSettings.<model>.effortLevel` in `~/.claude/settings.json`) and carries into later sessions. This machine has Opus 5.5 saved at `high`, so a `medium` handover would have silently run at `high`. The step is now always printed.
- The same-tier receipt branch still said to print only `/clear` and `/pickup`, contradicting the always-print rule. Eval 0 also expected the receipt to compare against the chat's current effort, which the skill says can't be read. Both fixed.
- The execution models said to leave subagent effort "at the model's default", but an Agent call without `effort` inherits the session's effort. Subagents now start at an explicit `medium`.
- Eval 0 still expected Template A's sections even when the new rules pick `opus`, which takes Template B. It now expects the sections of whichever template the recommended model takes.

**What the pass caught along the way.**

- `summarise-session/references/prices.json` had no `claude-fable-5-2` entry, so Fable 5.2 turns were reported as unpriced. Fixed in PR #46 with the pricing-page rates ($8 / $10 / $16 / $0.20 / $40; fast mode $16 / $80).
- PR #43's idle cache re-write pricing chose Haiku 5.5's prompt-length tier from the trimmed write, not the whole request. A 115K-token request was priced at $0.0075 instead of $0.0375. Fixed in that PR.
- Stale model prices outside handover: `adversarial-review/SKILL.md` called Fable "roughly 2.5×" Opus (it is 2× at Fable 5.2). Fixed in PR #48, which cites `prices.json` as the source.
