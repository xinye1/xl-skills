# The /steward instruction file

Claude Code's `/steward` watch (and the org-level PR Steward) reads `.claude/skills/steward/SKILL.md` in the repository as its instructions. These instructions can't lift the watch's own limits: it never merges, never edits `.github/`, `CLAUDE.md` or `.claude/`, and runs only its own short list of `git` commands. Within those limits, the file below makes the watch handle a PR the way `land` would. Then the PR comes back to `/land` for the merge in good shape.

Land's Step 6 offers to add it. Copy the block below to `.claude/skills/steward/SKILL.md` and commit it as its own commit (`chore(steward): add watch instructions`). Change what differs in this repo, for example the test command. Keep it short: the watch reads it on every pass.

~~~markdown
---
name: steward
description: How to look after a pull request in this repository while /steward or PR Steward watches it.
---

# Watching a pull request here

The PR was reviewed (CodeRabbit CLI), verified in the real app, and its description written for the approver before it was pushed. The merge happens later, through `/land`, which checks again everything you change. Your job is to keep the PR green and answered until then, with few, focused pushes.

## Findings and comments

- Check each finding or comment against the diff before you act. Reviewers, bots included, sometimes read the wrong code.
- If a comment is wrong, say why in the terminal report, with the code that shows it. Don't change code only to please a reviewer.
- No performative agreement: never "you're absolutely right", "great catch" or "thanks for catching that". The fix is the answer.
- A finding that needs a redesign, more scope, or a decision the docs don't make goes to the user. Don't decide it yourself.
- CodeRabbit comments: fix real defects. Decline style suggestions that go against this repo's conventions.
- After three rounds of review comments on the same PR, fix only defects someone would hit in normal use (a wrong command, a step that can't run, lost data, exposed credentials, a gate that lets unreviewed code through). List the rest for the user.

## Pushes cost CI runs

- Put all the fixes of one pass into one commit and one push.
- Run the project's fast checks before each push: <test command>, <lint command>.

## Tell the user what /land must recheck

In your status line, name each pushed commit that changes behavior, not only docs, tests or comments. `/land` sends those back through review and verification before it merges. If a fix changes behavior that the PR's docs describe, update the doc in the same commit, so the description stays true.
~~~

Why each part is there:

| Part | Land's rule it carries |
|---|---|
| Check findings against the diff, push back, no performative agreement | Step 4, "Consuming the reviewer's output" (`superpowers:receiving-code-review`) |
| Stop after three rounds | Step 4, "Stop after three rounds" |
| One push per pass | Step 4's invariant: a fix must not cost a CI run that could have been shared |
| Fast checks before each push | Step 3: don't push a red branch to let CI find the failure |
| Name behavior-bearing commits | Step 3b: a verdict covers only the commit it ran on |
| Update the doc in the same commit | Step 3c: the docs the reviewer approves must match the code |
