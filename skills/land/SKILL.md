---
name: land
description: Use when the user types /land, says "land it", "land the PR", "ship it", "ship the code", "ship the changes", "let's ship", "open a PR", "merge it", "release to main", or asks to push, PR, or merge current work, on GitHub or Azure DevOps — and when resuming any stage of that journey, committed-not-pushed, PR awaiting review, changes requested, approved-and-ready, or post-merge cleanup. Prefer over ad-hoc git, gh or az commands for anything on the branch→PR→merge→cleanup path; merge-side counterpart to the superpowers dev-loop skills. Not for resolving stray untracked files — that's git-triage. Claude Code's built-in /ship and /steward are separate commands only the user can type; land watches the PR itself after the push and merges when the gates pass.
---

# Land — end-to-end code shipping

This skill owns the full path from local changes to merged PRs to clean local state.

**Land and Claude Code's built-in `/ship` and `/steward`.** Claude Code reserves the names `ship`, `ship-local` and `steward`, so this skill was renamed from `ship` to `land`. The built-in `/ship` runs one same-model `/code-review` and has none of the gates below. Land keeps the gates before the push (independent review, verification, the docs the reviewer approves, the project's policy) and the merge and cleanup after it. For the time between, when CI runs and reviewers comment, land watches the PR in the background with `scripts/pr_watch.sh` (Step 6). The script polls with no model turn and wakes Claude only when something changes. Land fixes red checks, conflicts and comments with its own gates, and merges when Step 7's gates pass, so the user types nothing. Claude can't start the built-in `/steward` (only the user can), so it is an option the user can type, not the default. It hands off cleanly to and from the superpowers dev-loop skills (`using-git-worktrees`, `finishing-a-development-branch`, `requesting-code-review`, `receiving-code-review`, `verification-before-completion`) rather than duplicating or contradicting them.

The workflow is designed so that *any* starting state — uncommitted work, already-pushed PRs, a mix, or nothing to do — lands on the right entry point without the user having to specify.

## Before Step 0: the host, and the project's shipping policy

Two facts about the repository decide how the steps below are carried out. Settle both first, and name them in Step 0's one-line announcement ("Azure DevOps, with the project's policy `guardrail:ship-policy`", or "GitHub, with the default policy").

**The host.** Look at the remote (`git remote -v`):

- `github.com`: the commands below are GitHub's and apply as written.
- `dev.azure.com`, `ssh.dev.azure.com` or `*.visualstudio.com`: Azure DevOps. Read `references/azure-devops.md` (in this skill's folder) now. The steps and gates stay the same; it gives each step's `az` commands and what the host does differently (a 4,000-character description, comment threads instead of reviews, votes that aren't tied to a commit, policies instead of workflow files).
- Anything else: say which host it is and ask the user how PRs are opened and merged there. Don't guess commands.

**The project's shipping policy.** A team can have its own rules for shipping: who approves, which reviewers gate a push, how a release reaches `main`, whether a gate may ever be skipped, how work is tracked. Look for them in this order and use the first found. The names keep the word `ship` (`ship-policy`, `docs/ship-policy.md`), so policies written before the rename still apply:

1. a skill named `ship-policy` supplied by a plugin (it shows in the skill list as `<plugin>:ship-policy`) that applies to this repository (below);
2. `docs/ship-policy.md` in the repository;
3. a "Shipping policy" section in the repository's `CLAUDE.md`;
4. none of these: the default policy, `references/default-policy.md` (in this skill's folder). It states this skill's own defaults, and is the template a project copies to write its own.

**Whether a plugin's policy applies here.** A plugin installed for the user lists its skills in every repository on the machine, so a plugin's `ship-policy` must say which repositories it governs. Load each candidate with the Skill tool. The first line of its body must read `Applies to: <pattern>[, <pattern>…]`, each pattern `github.com/<owner>[/<repo>]` or `dev.azure.com/<org>/<project>[/<repo>]`. Write the remote `ship` pushes to in the same form: `github.com/<owner>/<repo>` (drop `git@`, `https://`, `ssh://` and `.git`, and write the `:` after the host as `/`, so `git@github.com:acme/app.git` is `github.com/acme/app`), or `dev.azure.com/<org>/<project>/<repo>` for each Azure DevOps form in `references/azure-devops.md`. A pattern matches when it equals that, or that starts with the pattern followed by `/`, ignoring case (`github.com/acme` matches `github.com/acme/app`, not `github.com/acme-labs/app`). A policy with no `Applies to:` line, or none that matches, doesn't apply: say so in one line ("`<plugin>:ship-policy` doesn't apply here: it is for `<patterns>`"), follow none of it, and go on down the list. If more than one matches, stop and ask the user which. The rule is the same for a plugin enabled only in this repository's `.claude/settings.json`. `docs/ship-policy.md` and `CLAUDE.md` need no such line: they live in the repository.

Where the policy and this skill differ, the policy wins, and where it is silent this skill applies. A policy typically:

- adds a step (the author is asked to approve before merging; a release procedure; a work item moved);
- replaces or tightens a gate (its own review ladder in place of Step 4's reviewer; no "skipped at the user's instruction" for verification or docs);
- fixes a convention (the base branch, the remote's name, merge commits only, an issue or work-item number in every commit);
- says where a tool comes from (pstack supplied by the project's own plugin set, so Step 3b's set-up check doesn't install or pin it).

A project's policy (one found above, and for a plugin's, one that applies here) can't be waived from inside a session: if the user asks for something it forbids, say what the policy says and stop. The default policy is the normal case for a personal repository. It adds nothing to this skill, so the user can still direct otherwise wherever this skill allows.

## Step 0: Detect starting state

First detect the base branch (used by several signals below):

```bash
BASE=$(git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | sed 's|refs/remotes/origin/||')
# Fall back: dev → main → master
```

Then run in parallel:

- `git status --porcelain`
- `git branch --show-current` (returns empty on detached HEAD — see caveat below)
- `git rev-list @{upstream}..HEAD --count 2>/dev/null || echo "no-upstream"`
- `git rev-list "origin/$BASE..HEAD" --count 2>/dev/null` (commits beyond base — used to disambiguate A2 from a brand-new empty branch)
- `gh pr list --state open --author @me --json number,headRefName,baseRefName,title,reviewDecision,statusCheckRollup`
- `gh pr list --state merged --author @me --limit 10 --json number,headRefName` (then cross-check each `headRefName` against `git branch` to find local branches that survived a remote merge)

Classify and announce the detected state in one line (e.g. "Resuming at merge for #42 — approved + CI green") before proceeding:

| State | Signal | Entry point |
|---|---|---|
| **R. Release** | the user asks for a release: the base branch into `main` | Under a project's policy, its release procedure. Under the default policy, "A release (state R)" below the table |
| **A. Uncommitted changes** | dirty tree (`git status --porcelain` non-empty), no open PR for current branch | Step 1 |
| **A2. Committed, not pushed** | clean tree on a feature branch with no open PR AND ((commits-ahead-of-upstream > 0) OR (`no-upstream` AND commits-beyond-base > 0)) | Steps 3b and 3c, then Step 4 |
| **A3. Iteration on existing PR** | dirty tree OR commits-ahead-of-upstream > 0, on a branch whose own PR is currently open | Commit any dirty work (Step 2 logic — reuse the existing branch). Run Step 3b on the unpushed commits if they change behaviour. Then push (Step 5 push only — PR already exists), refresh the body, and re-evaluate as B / B2 / B3 / B4 |
| **B. PR open, awaiting review** | clean tree, in sync with remote, open PR, `reviewDecision` is `null` or `REVIEW_REQUIRED` | Step 4 |
| **B2. PR open, changes requested** | clean + in sync, open PR with `reviewDecision: CHANGES_REQUESTED` | Step 4 — fix issues first, then re-review |
| **B3. PR approved, CI not green** | clean + in sync, open PR with `reviewDecision: APPROVED`, at least one check pending or failing | Step 6 |
| **B4. PR approved + CI green** | clean + in sync, open PR with `reviewDecision: APPROVED`, all checks passed (or `statusCheckRollup` empty — repo has no CI configured, treat as green) | Step 7 — skip straight to merge |
| **C. Mixed** | dirty tree, current branch has no open PR, but other branches do | Handle dirty tree through Steps 1–5, then loop open PRs from Step 4 at their own detected sub-state |
| **D. Post-merge cleanup** | `gh pr list --state merged` returns a PR whose `headRefName` still exists as a local branch and isn't the base branch or the source of a PR into `main` (a release leaves it) | Step 8. If the user is currently *on* that branch and the tree is dirty, stop and flag — the work belongs on a fresh branch off base, not on a stale-merged one |
| **E. Nothing to do** | none of the above match (e.g. clean tree on base branch, no open PRs, no surviving post-merge branches) | Report "nothing to ship" and stop — no git operations |

**Resolution order when multiple states match — evaluate top-to-bottom and stop at the first match:**

0. **R**, only when the user asked for a release; otherwise skip it
1. **D** — clean up surviving merged-PR branches before anything else
2. **C** — multi-context work; iterate
3. **A3** — PR for current branch already exists; iteration loop wins over generic "fresh changes"
4. **A** — dirty tree, no PR for current branch
5. **A2** — clean + committed + not pushed
6. **B4** → **B3** → **B2** → **B** — most-advanced PR state wins (approved + green > approved + red > changes requested > awaiting review)
7. **E** — nothing matched

**A release (state R), under the default policy.** It is the separate run in the Rules: the head is the release source and the PR's base is `main`.

1. **The source** is the branch the user named, else `$BASE` when it isn't `main`. When `$BASE` is `main` (the remote's default), ask which branch to release, suggesting `dev` if `origin/dev` exists. Never release `main` into itself.
2. **Fetch both**, then count: `git fetch origin main <source>` and `git rev-list --count origin/main..origin/<source>`. At 0, report "nothing to release" and stop.
3. **Find an open release PR, whoever opened it**: `gh pr list --state open --head <source> --base main --json number,author,title,isDraft,reviewDecision,statusCheckRollup` (no `--author`: a teammate may have opened it). If there is one, resume it at its sub-state (B to B4), with `<base>` as in item 4.
4. **Otherwise Steps 3 to 7**, on `<source>` checked out and pulled. In those steps, and in a resumed release PR's, `<base>` is `main`, so every diff and review base is `origin/main...origin/<source>`: Step 3b's range, Step 3c's and Step 7's docs ↔ code check, and Step 4's `--base origin/main`. Step 5 has nothing to push: it opens the PR with `--head <source> --base main`. Step 7 merges without `--delete-branch`, and there is no Step 8. Nothing these steps would commit is committed to `<source>`: a finding's fix (review, verification, the docs ↔ code check, CI) and Step 3b's generated verification skill go through their own PR into `<source>` (Rules), and the release run then resumes from the updated source.

**Caveats:**

- **Detached HEAD** (`git branch --show-current` empty): `rev-list @{upstream}..HEAD` will fall through to `no-upstream`, which would otherwise misclassify as A2. Treat detached HEAD as E and flag — the user should check out a branch first.
- **Empty `statusCheckRollup`** for B4: a repo with no CI configured returns an empty array; treat empty-checks as green (the equivalent of "nothing to fail"). If the repo *should* have CI but the array is empty, that's a config bug — flag rather than merging blind.
- **Draft PRs + pre-merge-gated CI:** an open *draft* hasn't run the gated CI yet, so empty `statusCheckRollup` on a draft is **not** B4-green — never merge it blind. A null-review draft classifies as **B** and resumes correctly at review → gate (Steps 4 → 6). CI coupling itself (push-triggered vs pre-merge-gated) is determined in Step 4 and decides whether review runs before or after the push.

Why this matters: superpowers' `finishing-a-development-branch` (Option 2) ends after `gh pr create` — its job is done. Land takes over from there. The granular detection is what lets the two flows compose without friction and lets the user invoke land at any point in the journey, including after a watch stopped with the session, or a `/steward` watch.

## Step 1: Identify logical change groups (State A or C)

Run `git diff --name-only` and `git status`. Group files by subsystem so each group is a coherent, independently reviewable PR.

Typical groupings by repo area: frontend/dashboard, backend/api, database/migrations, infrastructure/ci, documentation. Use whatever subsystem boundaries the repo's directory layout suggests — don't force a taxonomy that doesn't fit.

Do *not* bundle unrelated concerns into a single PR to save effort. Two small focused PRs review faster and merge cleaner than one mixed one.

## Step 2: For each group — branch + commit

Detect the base branch from the remote default:

```bash
git symbolic-ref refs/remotes/origin/HEAD | sed 's|refs/remotes/origin/||'
```

If that fails, fall back to `dev` → `main` → `master` in order.

Branch naming: `<type>/<short-description>` where `<type>` is one of `fix`, `feat`, `docs`, `ci`, `refactor`, `chore`, `test`, `perf`.

```bash
git checkout <base>
git pull origin <base>
git checkout -b <type>/<short>
git add <specific files>        # never -A or -. — keeps other groups' work out of this commit
git commit -m "<type>(<scope>): <imperative description>"
```

**Worktree awareness.** If `git rev-parse --git-common-dir` differs from `git rev-parse --git-dir`, the user is inside a `superpowers:using-git-worktrees` worktree. The branch already exists — reuse it rather than creating a new one. Remember the worktree path; you'll need it for cleanup in Step 8.

## Step 3: Run local tests + lint before push

This step exists to honor `superpowers:verification-before-completion`: no completion claims without fresh verification evidence. Pushing a red branch just to let CI catch it wastes a CI run and delays feedback.

Auto-detect the test command from repo markers:

| Marker | Command |
|---|---|
| `pyproject.toml` + `pytest` available | `pytest -x --ff` |
| `package.json` | `npm test --silent` (or `pnpm test` / `yarn test` if those lockfiles are present) |
| `Cargo.toml` | `cargo test` |
| `go.mod` | `go test ./...` |

Auto-detect lint similarly (best-effort — lint failure is not always blocking, but it's cheap to run):

| Marker | Command |
|---|---|
| `ruff` available + Python repo | `ruff check --fix <paths>` |
| `.eslintrc*` or `eslint.config.*` | `npm run lint` (or `eslint <paths>` if no script) |
| Rust repo | `cargo clippy` |

If tests or lint fail: fix the underlying issue, or revert the offending commit. Do not use `--no-verify`. Do not proceed past failure. If a pre-commit hook fails, fix it and create a *new* commit — do not `--amend` after hook failure (the commit didn't happen, so `--amend` would mutate the prior commit).

If no test command can be auto-detected, state that explicitly before pushing:

> No project test command detected — pushing without local verification.

Silent skipping is worse than no verification, because it lets future-you assume the tests ran.

## Step 3b: Prove it works in the real app (verification gate)

Tests passing and a clean review say the code looks right. They are not proof that the behavior works, because neither runs the change the way a user would. This gate does, before the first push, in every CI coupling.

**When it applies.** The change alters behavior a user or caller can observe: a UI, a CLI's output or exit code, an API response, data written. A change to docs, tests, comments, lint or CI config only gets one line in the PR body instead: `Verification: not applicable (<docs only | tests only | …>)`.

**Who gives the verdict.** A fresh subagent that did not write the change (`Agent`, `general-purpose`). An author checks what it meant to build, so the authoring session's own checks don't count as the verdict (run them first anyway: they're cheap). Brief it with:

- the diff range (`git diff origin/<base>...HEAD`) and one line on what the change is meant to do;
- the repo's verification skill (`.claude/skills/verify-*/SKILL.md` with a `features/` map beside it). It drives the mapped features the diff touches, through every entry point the map lists for them, and where it helps, the same journey on `origin/<base>` (in a scratch worktree) to show the before and after. Behavior the diff adds or changes that no feature file covers is a gap in the map: it adds the feature file (or the missing entry point) in this PR, following the map's own format, and drives it. It never returns a pass for changed behavior it didn't drive;
- what to return: `PASS`, `PASS+NOTES`, `INCOMPLETE` (some changed path couldn't be driven; name it and the unmet precondition) or `FAIL`, the commit it ran on, each feature and entry point driven, the commands and what they showed, and the evidence paths;
- keep evidence outside the repo and its worktrees, in a durable folder such as `~/verify-evidence/<repo>/<branch>/<run>/` (Step 8 deletes the worktree, and with it anything inside, ignored or not; on WSL `/tmp` is RAM-backed and a restart wipes it). If the repo's verify skill writes evidence inside the repo, copy it out before cleanup. Never commit it;
- any formal verification skill that covers changed code ("Code with a formal check", below), to compare with the diff and rerun;
- "do not edit product code; report what you find."

**Set-up check: verification is a standard step, like review, so missing tools block.** Check these before anything else in this step. Each missing piece stops shipping until the user confirms setting it up:

1. **pstack is installed** (always, even when the gate doesn't apply to this change): the key `pstack@cursor-plugins` is under `plugins` in `~/.claude/plugins/installed_plugins.json`. A pstack from another marketplace doesn't count: it isn't the pinned copy. When the project's shipping policy says pstack comes with the project's own plugins (the key is then `pstack@<their marketplace>`), that install and its pin are theirs: follow the policy's instructions if it is missing, and skip the rest of this item. If it isn't, stop and ask: "Verification needs pstack (poteto's skills, MIT). Install it now?" On a yes, run `bash <skill dir>/scripts/pstack-pin.sh bump <sha>`, where `<sha>` is the commit under "Pinned at" in xl-skills' `docs/upstream.md`. It pins the `cursor-plugins` marketplace to that commit in `~/.claude/settings.json` and installs pstack there. pstack is pinned, never auto-updated. If it is installed but that marketplace entry has no 40-character `ref`, offer the same `bump` to pin it. If the `SessionStart` hook that runs `pstack-pin.sh check --hook` is missing from `~/.claude/settings.json`, offer to add it (the README has the entry). A hook that names `skills/ship/scripts/pstack-pin.sh` is from before the rename and fails: offer to change `ship` to `land` in it. It is what tells the user when upstream has moved, with what's new, and asks whether to move the pin.
2. **The repo has a verification skill** (only when the gate applies): `.claude/skills/verify-*/SKILL.md` with a `features/` map beside it. A formal verification skill (below) has no such map and doesn't count: it checks a property and never drives the app. If the repo has none, stop and ask: "This repo has no verification skill. Generate one now with pstack's `create-verification-skill`? It interviews the repo, writes the skill and a feature map, and proves it end to end once." On a yes, run the generator (below), then commit its output as its own commit on this branch (`chore(verify): add verify-<app> skill`), so the PR that first needs it carries it. Then run the gate with it.

On a no, shipping stays blocked. The only way past is the user saying explicitly to ship without verification. Then the PR body says `Verification: skipped at the user's instruction (<their reason>)`, and Step 7 accepts that.

**Starting a pstack skill.** pstack's skills can't be started with the Skill tool (they set `disable-model-invocation`; tested). Either the user types `/pstack:<name>`, or, with their go-ahead, you find the plugin's folder (`python3 -c "import json,os,sys;p=json.load(open(os.path.expanduser('~/.claude/plugins/installed_plugins.json')))['plugins'];k='pstack@'+(sys.argv[1] if sys.argv[1:] else 'cursor-plugins');v=p.get(k);print(v[0]['installPath']) if v else sys.exit('not installed: '+k)" <marketplace>`, giving the marketplace when the project's policy supplies pstack (item 1 above); otherwise leave it off and it takes `pstack@cursor-plugins`, the copy item 1 pins, never another marketplace's), read its `docs/harness/claude-code.md`, then read `skills/<name>/SKILL.md` and follow it. A plugin installed during this session works this way at once, and its `/pstack:` commands appear from the next session. pstack supplies the generator, `create-verification-skill`, and its upkeep pass, `maintain-verification-skill`, which you suggest when a map has drifted in more than the features one change touches. The formal pair (`create-` and `maintain-formal-verification-skill`, below) starts the same way. Don't copy its text into this skill: it changes when the pin moves.

**On the verdict.**

- `FAIL`: fix the cause, rerun Step 3, and send a fresh verifier. Don't argue a FAIL down; if the verifier drove the wrong thing, say so in the PR body with the evidence.
- The map is wrong about an app that works (a renamed button, a new entry point): fix the map in this PR, under the verify skill's folder, and re-drive that feature.
- Something unrelated to the diff is broken: report it to the user as a finding; keep it out of this PR and don't paper over it in the map.
- A changed path the verifier couldn't reach (needs a login, an entitlement, an external system) makes the verdict `INCOMPLETE`, with the unmet precondition. `INCOMPLETE` doesn't pass Step 7: get the precondition met and verify again, or ask the user. Only their explicit go-ahead to skip that path lets it through, recorded in the PR body as `skipped at the user's instruction (<path>, <reason>)`.

**A claimed number gets checked too, even when the gate above is "not applicable".** If the PR or any commit in it claims a measured number (a speedup, a regression, a throughput, an eval score), including a docs-only PR that reports one, a fresh verifier checks it before it counts.
A performance number goes through pstack's `benchmark-checklist`, and any other number, such as an eval result, through its `principle-explain-the-number`. The PR states what that skill's checks produced.

A number that couldn't be checked is reported as unchecked or inconclusive, never as a gain.

**Code with a formal check gets it rerun, even when the gate above is "not applicable".** Some repos have a project skill that runs a model checker, a prover or another verifier against named code (from pstack's `create-formal-verification-skill`; find it by its description, since its name isn't fixed). When the diff touches code that skill covers, follow it. First compare the model with the changed code, whether or not the change was meant to alter what it describes: a check that still describes the old code passes and proves nothing. Where they differ, update the model in this PR from the code, then run the check and show that it can still fail. A property the current code breaks is a `FAIL`; never weaken the property to pass. If covered code also changed in earlier commits since the skill's recorded sync commit, suggest `maintain-formal-verification-skill`. A formal pass covers the model or the bound, so it is added to the verifier's verdict and never replaces it. A fresh verifier does this, also when the app gate is not applicable: whether the model matches the code is a judgement, so the author doesn't make it. Put a `Formal:` line under `## Verification` with the check, its bounds, its result and the commit. Any later change to covered code, a refactor included, needs the check rerun, and Step 7 holds the merge on a failed or outdated one. As with the app gate, only the user's explicit instruction gets past it, recorded as `Formal: skipped at the user's instruction (<reason>)`.

When no such skill covers the code, *offer* `create-formal-verification-skill` for a diff that changes concurrency, retries or idempotency, a state machine, a parser, or an invariant whose break loses money or data. It is consent-gated and never blocks: it costs far more than a test, so say which one property you would check and why tests don't reach it. Name the generated skill `formal-<area>`, not `verify-<area>`, so it isn't taken for the app's verification skill.

**A verdict covers the commit it ran on.** If a review fix (Step 4) or CI fix (Step 6) later changes behavior-bearing code, the verdict no longer covers the head. Land verifies its own fix again before it pushes it (in a push-coupled repo, Step 4 runs before the first push). A fix that the built-in `/steward` pushes goes out before this gate. Step 7 holds the merge until a Step 3b verdict covers the head: a verifier's pass, or the user's explicit go-ahead to skip verification. Fixes to docs, tests or comments only don't need it; check with `git diff --stat <verdict-sha>..HEAD`.

Put the verdict in the PR body (Step 5, `## Verification`): the verdict, the commit, the features and entry points driven, the key observations, and where the evidence is.

## Step 3c: The docs the reviewer approves

A teammate approves the PR. They decide from the description, not by reading all the code. So the description carries the documents written during the work: intent, design, decisions, grill answers. If the code follows those docs, approving the docs approves the PR. This step makes that true before the first push, in every CI coupling. The full rules, the description template and the check's brief are in `references/pr-description.md` (in this skill's folder). Read it before this step.

1. **Size it.** A trivial change, such as a typo, a dependency bump with no change in behaviour, or a one-line fix whose commit states the cause, gets `Docs: none needed (<reason>)` and skips to Step 4. Everything else continues.
2. **Find the docs.** These are the specs, plans, ADRs, grill records, review logs and method notes this branch adds, changes or follows. Some decisions are written down only where the reviewer can't see them: in the decision log on this machine, or only in chat. Write those into the repo docs now, as part of this PR.
3. **A change that needs a doc and has none stops here.** That is a change with a decision a reviewer should weigh. Ask: "This PR makes decisions a reviewer should weigh (<list>), and no doc records them. Write one now from this session?" On a yes, write it in the repo's docs convention and commit it on this branch. On a no, shipping stays blocked unless the user explicitly says to ship without docs. Then the description says `Docs: skipped at the user's instruction (<reason>)`. When the whole story fits in the description, as with a bug's diagnosis or a small change's one decision, the description is the doc.
4. **Check that the code follows the docs.** Send a fresh subagent with the diff range and the doc paths only (the brief is in the reference). Resolve every gap it finds before review is requested. Update a doc that is out of date, fix code that strays from the doc, or list a deliberate difference with its reason. Commit the fixes, then run the check once more on that commit. No gap stays unlisted. A verdict says only what was true of the PR when it ran, so the check runs again right before merging (Step 7). A code fix made here, after review or CI has already run, goes back through them.

## Step 4: Independent code review

Review is **mandatory before every merge** — land never merges code that hasn't been independently reviewed. What changes is only *when* review runs relative to the push, and that's set by one repo fact: **does CI run on push, or only at a merge gate?** Determine it once, from the workflow triggers:

```bash
grep -REn 'on:|push:|pull_request:|types:|synchronize|ready_for_review|merge_group|workflow_dispatch' .github/workflows/ 2>/dev/null || echo "no workflows — no CI"
```

| CI coupling | Signal in `.github/workflows` | Push cost | Review timing |
|---|---|---|---|
| **Push-coupled** | fires on `push:` to the base branch, or `pull_request` whose `types` include `synchronize` (the default when `types` is omitted) | every push = 1 CI run | **pre-push** |
| **Pre-merge-gated** | `pull_request` `types` limited to `ready_for_review`, and/or `merge_group`, and/or `workflow_dispatch` — **no** `push`/`synchronize` | free | **post-push** |
| **No CI** | no workflows (`statusCheckRollup` empty in Step 0) | free | post-push (simplest) |

**The invariant, all three:** a review-driven fix must never trigger a CI run that the first push already paid for.

- **Pre-merge-gated / no CI → review post-push (the default, simplest path).** Push is free, so push first — Step 5 opens the PR **as a draft** when CI is gated — then review the PR diff (`gh pr diff <pr>`), fold fixes with more free pushes, loop to `APPROVE`. Only then open the merge gate (Step 6): that one action is the single CI run, on already-reviewed code. Interruptions and resumes are harmless here — a resumed review just costs free pushes, never a wasted run.
- **Push-coupled → review pre-push.** Each push costs a run, so review the **local diff before the first push** (`git diff origin/<base>...HEAD`, or the working tree for uncommitted work; the CodeRabbit CLI reviews the local repo, no PR needed), fold fixes into the commit(s), then push once (Step 5). This is the best a push-coupled repo allows, and it is fragile: resuming an already-pushed PR (States B/B2) forces a post-push review, and a fix then costs a second run. **If that recurs, convert the repo to pre-merge-gated CI** — drop `push`/`synchronize` so CI fires only at the gate. Fix the coupling at the source instead of choreographing around it.

**Order of Steps 4–6 by coupling:** push-coupled = **4 → 5 → 6** (review, then push, then CI); gated / no-CI = **5 → 4 → 6** (draft-push, then review, then open the gate + CI).

**Primary reviewer:** the **CodeRabbit CLI, run inline from the orchestrator** — a separate inference process *plus* deterministic static analysis, so it is genuinely **independent** of a Claude coding agent that authored the code. It reviews **local** changes directly — no PR or push needed — which is what lets the push-coupled path review pre-push.

**Run it inline, NOT via the `coderabbit:code-reviewer` subagent.** The subagent summarises the CLI's output, and a rate-limit abort (`✗ Review limit reached … wait N minutes`, exit 1, **nothing reviewed**) summarises to the same thing a genuine clean pass does: "APPROVE, no findings". The distinguishing evidence — the error string and the exit code — is exactly what the summarising layer discards, so a merge gate can go green on a review that never ran. Measured 2026-07-03: a subagent returned APPROVE on a commit where the CLI had hit the limit and reviewed nothing. The failure is silent and intermittent, so "it has worked so far" is not evidence against it. A subagent is acceptable **only** when it invokes a wrapper that fails loud on abort and writes the verdict somewhere durable, and reports just that wrapper's exit code — never when it interprets raw CLI output.

Capture the run (`> file`) and require its own trailer — `Review complete` plus the findings count — as the proof it completed.

**Run it through `scripts/cr_review.sh` (in this skill's folder).** It queues sessions that share the CodeRabbit rate limit, waits out the limit, re-fetches the base before each attempt, and exits 0 only when the run's own trailer says it completed (1 = the CLI failed otherwise, 3 = gave up after 3 hours). Run it in the background and read its output file: `bash <skill dir>/scripts/cr_review.sh <out-file> --base origin/<base> --committed`. A trailer of `Review completed with warnings` / `unverified findings` with no findings is weaker than a clean pass: the CLI dropped findings it couldn't verify. Treat it as reviewed, but also take the CodeRabbit app's review when the PR is marked ready (the app skips drafts).

**Fallback:** `feature-dev:code-reviewer` if coderabbit is unavailable — but treat this as a **degraded gate, not an equivalent**: it is a *same-model* reviewer (a Claude subagent reviewing Claude-authored code), so it produces correlated findings and cannot catch failure modes that Claude-class models systematically miss. When the fallback is the only reviewer, lean on the repo's deterministic checks (Semgrep / secret-scan / linters) as the independent backstop and weight the human merge decision accordingly.

Run **one** primary reviewer per change set — stacking same-model reviewers adds no rigor (correlated verdicts, not independent ones). Independence requires a different inference stack or deterministic tools, not a second same-model pass.

**Optional blast-radius check:** on a small diff that touches something shared, offer pstack's `blast-radius`. That means a wire format, a schema or DB column, a public API, a config flag, or a library upgrade. Like `nuclear-code-review`, it is consent-gated and never runs on its own. It looks for breakage outside the diff, which neither reviewer covers. It names the one fact the change is safe because of, and proves it by running real code. Skip its multi-model (`arena`) and `unslop` steps. Its "Before you merge" test goes into this PR.

**Optional structural gate:** on structurally heavy diffs (new abstractions, cross-module restructuring, a file ballooning), *offer* `nuclear-code-review` at this step — consent-gated, never auto-dispatched. It is not a second correctness reviewer, so the one-primary-reviewer rule is untouched: it reviews an orthogonal surface (maintainability, abstraction quality, missed simplifications) that CodeRabbit's correctness pass doesn't gate. Run it before the merge gate opens, so accepted restructurings land as part of this change set rather than as post-merge debt.

Point the reviewer at the **diff under review**: `--base origin/<base>`, always a remote-tracking ref (a bare branch name resolves to the local branch, which can sit far behind), and `--committed` when the working tree is dirty. For the **degraded fallback** subagent, dispatch with the diff (`gh pr diff <pr>` once pushed, *not* the working tree) and require `APPROVE` or `REQUEST_CHANGES` + issue list.

**Preserve the review where the PR can show it.** CodeRabbit's Free plan posts only a summary walkthrough on private-repo PRs — no file:line findings — so a CLI review that stays in the terminal leaves no record of what gated the merge. Publish the captured output to the PR (`gh pr comment <pr> --body-file`, or a repo wrapper such as `scripts/cr_review_to_pr.sh`), and re-publish after folding fixes so the PR carries the review of the tree that actually merged.

**Consuming the reviewer's output — apply `superpowers:receiving-code-review`:**

1. **Verify each reviewer claim against the diff under review before acting** — the local diff (`git diff origin/<base>...HEAD`) pre-push, or `gh pr diff <pr>` once pushed. Subagent reviewers sometimes read the wrong tree, producing false alarms about code that isn't actually in scope. Cross-check every non-trivial comment against the actual diff.
2. **Push back with technical reasoning when a comment is wrong.** Don't implement feedback just to seem cooperative.
3. **No performative agreement.** Never write "you're absolutely right", "great catch", "thanks for catching that", or similar. Just fix it, or just push back — the code change itself is the acknowledgment.
4. **One issue at a time, test each fix.** Clarify unclear items before implementing anything.

**On real findings:** fix → fold in (gated / no-CI: push to the branch — free; push-coupled: amend or add a fixup commit, stays local) → re-review the updated diff → loop. If the CLI says "No fresh detailed file review was performed", it has only repeated the earlier findings: run it again with `--fresh`. On `APPROVE`, continue — gated / no-CI: Step 6 (open the gate); push-coupled: Step 5 (push) if not yet pushed, else Step 6.

**Stop after three rounds.** Review finds most of what matters in its first two rounds. On code it then usually comes back clean. On skills and procedure docs it rarely does. It keeps asking what happens if something changes between two steps, each fix adds a step, and the new step draws the next question. Across 45 sessions, about 1 in 10 late-round findings was a defect a user would hit (refinement log, 2026-11-20). So:

- **Rounds 1 and 2:** fix every real finding.
- **From round 3:** fix only a defect someone would hit in normal use: a wrong command, a step that can't run, a gate that lets unreviewed code through, lost data, exposed credentials. A race counts only if something likely triggers it. Decline the rest, one line each in the PR's `## Review`, or file an issue for one worth weighing later.
- **Then stop.** If round 3's fixes need checking, a fourth round checks them, and anything new it raises follows the round-3 rule. If that round still finds a normal-use defect, ask the user before going on.

The same limit applies to the fallback reviewer.

## Step 5: Push + create PR

When this runs, and whether the PR is a draft, follows the CI coupling from Step 4:

- **Pre-merge-gated CI:** push *before* review and open the PR **as a draft** (`gh pr create --draft`) — the draft push does not open the merge gate, so no CI fires yet. You'll review post-push (Step 4) then flip it ready in Step 6.
- **Push-coupled CI:** review already happened pre-push (Step 4), so create the PR normally — this first push is the only CI trigger as long as you don't iterate post-push.
- **No CI:** create normally; nothing is triggered either way.

The body is written for the teammate who approves the PR, and for an agent reviewing it. Build it from the template in `references/pr-description.md`, with these headings in this order:

- `## Why`
- `## For the reviewer`: the decisions to weigh, ranked, each linked to its doc section
- `## Docs`
- `## Docs ↔ code`: Step 3c's verdict
- `## Change map`
- `## Test plan`
- `## Verification`
- `## Review`

Put the key decisions in the body and link to the docs for the detail. Most reviewers won't open the links, and an agent gets the decisions in one read. Link to docs at the head commit (`gh browse <path> --commit=$(git rev-parse HEAD) --no-browser`, the full SHA), never at the branch, which merging deletes. Give the repo path beside each link. The `## Verification` section reads:

```markdown
## Verification
<PASS | PASS+NOTES | INCOMPLETE | FAIL | not applicable (reason) | skipped at the user's instruction (reason)> at <sha>, by a fresh verifier (Step 3b)
- <feature / entry point driven>: <what was observed>
- Formal: <check, bounds, result, at <sha>> (only when the diff touches formally checked code)
- Evidence: <where it is>
```

Write the body to a file, then create the PR:

```bash
git push -u origin <branch>
gh pr create [--draft] --base <base> --title "..." --body-file <body-file>
```

When a later push changes the docs, or a check runs again, refresh your sections of the body. Keep the blocks other tools append, such as CodeRabbit's summary (the reference says how).

The `Closes #<n>` footer is REQUIRED whenever the work has a tracking issue — the merge event is what closes delivered-work issues (never an out-of-band `gh issue close`). One line per issue this PR delivers, and when the PR completes a feature, also `Closes #<feature-parent>` — GitHub sub-issues don't auto-close the parent. A tracking issue is not compulsory, so that a personal repository or a team working without a board isn't held up. When the work has none, say so before opening the PR and ask the user once to confirm shipping without one. On a yes, omit the footer and end the description with `Tracking: none, confirmed by the user`. Don't ask again for the same PR. A project's shipping policy can make one compulsory, or say it is never needed.

A repo's `.github/pull_request_template.md` isn't applied with `--body-file`; the reference says how to combine them.

Stash the PR number for Steps 6–8.

## Step 6: Open the merge gate, then watch the PR

How CI gets triggered depends on the coupling from Step 4:

- **Push-coupled:** the Step 5 push already triggered CI.
- **Pre-merge-gated:** the gate is what fires the single run. **Invariant for *when* to open it:** only after local tests (Step 3) and review (Step 4) pass *and* you intend to merge — never before review (that wastes the run). The exact moment is a judgement call, not a fixed ritual. Mechanism options:
  - `gh pr ready <pr>` (draft → ready) — cheapest, keeps the PR's path-filter, but *overloads* GitHub's "ready for review" as the CI trigger (fine when no human is waiting on the draft→ready signal).
  - `gh workflow run <ci.yml> --ref <branch>` (`workflow_dispatch`) — keeps "ready for review" as a human signal, but runs the full suite (no PR diff base → no path-filter, more minutes).
  - enqueue to the merge queue if the repo gates on `merge_group`.
- **No CI:** `statusCheckRollup` is empty — nothing to wait for; go to Step 7 unless reviewers must still approve.

**Then watch the PR in the background (GitHub).** CI, the CodeRabbit app and human reviewers can take hours or days. Land watches the PR itself, so the user types nothing, and the session spends no model turn while nothing changes. Skip the watch when there is nothing to wait for: no CI and no approval that the project's policy requires, or CI already green on the head with every required approval in. Then go to Step 7.

1. **Start the watch** with the Bash tool's `run_in_background`, and keep its state file outside the repo:

   ```bash
   bash <skill dir>/scripts/pr_watch.sh <pr> --state-file ~/.claude/land-watch/<owner>-<repo>/<pr>.json
   ```

   Add `--pushed <sha>` (the full 40-character SHA from `git rev-parse HEAD`) when you pushed `<sha>` since the state file was last written (on a resumed PR).

   It polls the PR every 2 minutes with `gh` (`--interval SEC` changes this) and exits when something needs Claude: a check fails, every check has finished with results that differ from the last handled ones, the set of comments, reviews or inline comments from anyone but your `gh` account changes, tracked by ID so a deleted comment plus a new one still counts (your own replies don't wake it), a new head commit, a merge conflict starts or ends, or the review decision changes. A check that starts, or passes while others still run, doesn't wake it. On a first watch, check results and a conflict that are already there wake it at once. Exit 3 means the PR was merged or closed, 4 that 7 days passed with no event (`--max-hours H` changes this), 2 that `gh` failed 10 times in a row, and 64 bad arguments or no `jq`. Don't poll or sleep while it runs: its exit is the notification.
2. **Tell the user in one line**, and end the turn: "PR #<n> is open, reviewed and verified. I'm watching it in the background and will fix CI failures, conflicts and review comments, and merge when every gate passes. Keep this session open; if it closes, type `/land` to resume."
3. **On each event (exit 0)**, read the summary the script prints, then act on what changed:
   - **A failed check:** read the log (`gh run view <run> --log-failed`) and fix the root cause as in Step 3.
   - **A new comment, review or inline comment:** read the new ones (`gh pr view <pr> --comments`, `gh api repos/{owner}/{repo}/pulls/<pr>/comments`). Handle each as Step 4's "Consuming the reviewer's output" says: check it against the diff, push back when it is wrong, and reply in its thread. Step 4's round limit applies. A redesign goes to the user.
   - **A merge conflict:** fetch the base and merge it into the branch (`git fetch origin <base>`, then `git merge origin/<base>`), resolve it, and run Step 3. Don't rebase: a force-push rewrites the commits that review and verification covered.
   - **A new head that you didn't push:** a teammate pushed. Fetch it (`git fetch origin <branch>`, then `git merge --ff-only origin/<branch>`), and send its code through Step 4, and through Step 3b when it changes behavior.
   - **Every check finished green, or the review decision changed:** go to Step 7. A CodeRabbit app check that ended `NEUTRAL` because of its rate limit counts as green here; Step 7 says when it blocks the merge. If changes were requested, handle them as state B2.

   Land's own fixes keep every gate. Commit them with the hooks on, as one commit per pass. Send every fix through Step 4's review before the push, and behavior changes through Step 3b too. Fixes to docs, tests or comments don't need Step 3b. A fix to formally checked code reruns its check, even when behavior stays the same. Refresh the PR body when the docs or a verdict change (Step 5).
4. **Start the watch again.** After your own push, add `--pushed <sha>` with the full SHA of the head you pushed (`git rev-parse HEAD`): a short SHA never matches GitHub's head, so it causes a false event. The watch then accepts that head and waits for its checks, and keeps every other event, such as a comment that came while you worked. In a pre-merge-gated repo, first start the one CI run on the new head with the mechanism chosen above, because a push to a ready PR fires nothing: `gh pr ready --undo <pr>` then `gh pr ready <pr>` for a `ready_for_review` trigger, `gh workflow run` for `workflow_dispatch`, or the merge queue for `merge_group`. With no push (a reply only, or a finding you declined), add `--handled`. Each restart after an event needs one of the two: the watch keeps an event pending until then, so an event that a closed session left unhandled is reported again.
5. **On exit 3**, a merged PR goes to Step 8, and a closed one is reported and left. **On exit 4 or 2**, report it to the user and stop. `/land` resumes later.

**Merge without asking** when Step 7's gates pass. The user asked for the PR to land, and Step 7's gates are the condition. A project's policy that asks the author to approve each merge still applies: then ask.

**If the session closes**, the watch stops. Step 0 classifies the PR again at the next `/land`, and Step 6 starts the watch from the state file without `--handled`, so the event it was handling, and the events it missed, wake it at once.

**A release PR (state R)** is watched the same way, but nothing is committed to its head, which is the release source. A fix goes through its own PR into the source (Rules), and the watch then wakes on the new head.

**The built-in `/steward`, at the user's choice.** A user who prefers Claude Code's own watch can type `/steward +coderabbitai` in place of land's watch. Stop land's watch first (`TaskStop`), so two watches don't act on one PR. Then tell the user to type `/steward stop`, then `/land`, when CI is green and every required approval is in. In a pre-merge-gated repo, tell them to come back after the watch's first fix push instead. Step 7's "Coming back from `/steward`" applies. Know its limits before offering it:

- `+coderabbitai` makes the watch read the CodeRabbit app's comments, which it ignores by default. Leave it off when the repo has no CodeRabbit app.
- It reads `.claude/skills/steward/SKILL.md` as its instructions. Offer to add one from `references/steward.md` as its own commit, before Step 5's push when you can, so Step 4's review covers it. Never add it unasked.
- It skips the repo's git hooks, and Step 7 runs their checks only after its pushes. Don't offer it in a repo with a hook that must stop a push, such as a secret scan in `pre-push`, or a hook that can't run in Step 7.
- It pushes a behavior-changing fix before Step 3b verifies it, so the PR's head can carry unverified code that CI and reviewers see. Step 7 still holds the merge until a Step 3b verdict covers that head. This is accepted: the gate is at the merge, and making the watch stop for each such fix would take away the reason to choose it.
- It never merges, and doesn't start in plan mode, bypass mode, a background session, with Remote Control on, or on native Windows. Never offer it for a release PR: it commits straight to the release source.

**Inline wait (Azure DevOps, or when the user asks for no background watch).** `pr_watch.sh` uses `gh`, so on Azure DevOps watch as `references/azure-devops.md` says.

```bash
gh pr ready <pr>          # gated CI: draft → ready triggers the one run (or: gh workflow run / enqueue)
gh pr checks <pr> --watch
```

On failure: inspect logs (`gh run view --log-failed` for the failing run), fix the root cause, then re-trigger exactly one run — push-coupled: push (reruns automatically); gated: flip back to draft (`gh pr ready --undo <pr>`), fix, mark ready again. Don't merge with red CI.

## Step 7: Merge

**From land's own watch (Step 6)**, go straight to the gates below: its commits were made with the hooks on and went through Step 4 and Step 3b. Stop the watch first (`TaskStop`) if it still runs, so it can't act on a head you are about to merge.

**Coming back from `/steward`.** Step 0 classifies the PR again: B4 when a person approved it, B when no one must approve it, as under the default policy. As B, Step 4 reviews only the commits since its last round, and Step 6 starts no new watch: the user chose `/steward` for this PR. When the user comes back from it, Step 6 goes on to Step 7, or to the inline wait if CI hasn't run on the head yet. In a pre-merge-gated repo, start that run first as the end of this paragraph says, because `gh pr ready` alone does nothing on a ready PR. If a watch is still on, ask the user to type `/steward stop` first: the watch blocks merges, and its next push could land between the check and the merge. Then fetch the watch's pushes and bring the checkout to the PR's head (`git fetch origin <branch>`, then `git merge --ff-only origin/<branch>`). If local changes or a diverged branch stop the fast-forward, stop and tell the user. Every check below runs on that head. Read what the watch pushed (`git log <last-reviewed-sha>..origin/<branch>`). The watch's git commands skip the repo's git hooks, so the Rule "never skip hooks" isn't met for its commits yet. Run the checks those hooks run on the head now, for each hook type the repo installs (look in `.git/hooks` or `core.hooksPath`). With pre-commit, `pre-commit run` runs only the `pre-commit` stage by default, so give each installed stage: `pre-commit run --hook-stage <stage> --from-ref origin/<base> --to-ref HEAD` for `pre-commit` and `pre-push`, and for `commit-msg`, `pre-commit run --hook-stage commit-msg --commit-msg-filename <file>` on each new commit's message. Without pre-commit, run the repo's hook scripts with the inputs git gives them. A failure is fixed like a Step 3 failure. Commits that change code go back through Step 4's review, and through Step 3b when they change behavior. Then make sure CI ran on the head itself: in a pre-merge-gated repo, checks from before the watch's pushes don't count, and an empty `statusCheckRollup` on a moved head is not green. Run CI again for one run on the head. `gh pr ready` does nothing on a PR that is already ready, so flip it back first (`gh pr ready --undo <pr>`, then `gh pr ready <pr>`), or use `gh workflow run` or the merge queue as Step 6 lists.

When review is done (Step 4): `APPROVE`, or stopped under Step 4's limit with no normal-use defect open and each declined finding listed in `## Review`, **and** all CI checks are green **and** the PR carries a Step 3b verdict of `PASS` or `PASS+NOTES` that covers its head (or a reasoned `not applicable`, or `skipped at the user's instruction`) **and** any formal check that covers changed code passed on its current version, or was skipped at the user's instruction (Step 3b) **and** a docs ↔ code verdict of `COVERED` (with every difference listed) from a check run right before merging, on the PR as it is now (or `not run (trivial: …)`, or `skipped at the user's instruction`). A PR resumed from Step 0 (States A2, B to B4) with no verdict in its body, or one older than a behavior-bearing change, goes through Step 3b first. Then:

- If its body lacks the reviewer sections, it goes through Step 3c first. A trivial PR needs only `## Why` and `Docs: none needed (<reason>)`, which also stands in for the check.
- If the user explicitly said to ship without docs, `Docs: skipped at the user's instruction (<reason>)` stands. There is nothing to check, and the verdict line says so rather than claiming a check ran.
- Otherwise, run the docs ↔ code check (the brief is in the reference) on the PR's current head, base and docs, and put its verdict in the body. Resolve a gap it finds as Step 3c says. On an open PR the fixes are pushed before the body is refreshed, and like any new commit they go back through Step 4, and through Step 6 when CI runs. Then the check runs again.

**The CodeRabbit app's check is not CI.** When the app hits its rate limit, its check ends as `NEUTRAL` ("Review rate limited"). That is not a failure, and it is not a review of the head. It doesn't block the merge when a clean CodeRabbit CLI review (Step 4) covers the head. After a CLI trailer of `Review completed with warnings`, Step 4 also needs the app's review: wait for the limit, then ask the app again with a `@coderabbitai review` comment. Never count the `NEUTRAL` check as the review.

If a teammate has already approved and the description then changes, tell them what changed, because they approved the earlier version.

Merge the head the check ran on, so a push that lands during the check can't merge unchecked. If the head has moved, GitHub refuses, and the gate runs again:

```bash
gh pr merge <pr> --merge --delete-branch --match-head-commit <checked-sha>
```

Don't use auto-merge (`--auto`): a head pushed while it waits can merge without the check. Wait for Step 6 to go green, run the gate, then merge.

The `--delete-branch` flag removes the remote branch. Step 8 removes the local branch and any worktree.

## Step 8: Local cleanup

This mirrors `superpowers:finishing-a-development-branch` Option 1 (local merge + cleanup), except the merge already happened on GitHub via a regular merge commit. The cleanup itself is the same:

```bash
git checkout <base>
git pull origin <base>           # picks up the merge commit
git branch -d <merged-branch>    # safe delete
```

Use `-d`, not `-D`. If safe-delete refuses ("branch not fully merged"), that means `git pull` didn't pick up the merge commit — don't force. Investigate: check `gh pr view <pr> --json mergeCommit`, verify you're on the right base, verify the remote branch really got deleted. A stuck safe-delete usually indicates a real problem, not friction to bypass.

**Worktree cleanup.** If the work happened in a worktree (detected in Step 2):

```bash
git worktree remove <worktree-path>
```

If the worktree has uncommitted changes for some reason, this will refuse — investigate rather than `--force`. **A worktree folder that is already gone** (a worktree in a scratchpad or `/tmp` can be cleared): `git branch -d` then refuses because git still lists the branch as checked out in a worktree, or `git worktree remove` says `is not a working tree`. First compare the path with `git worktree list`, because a mistyped path gives the same error. When the folder doesn't exist (the list marks it `prunable`, or doesn't show it), run `git worktree prune`, then the branch delete again: the merge holds every pushed commit. Tell the user the folder was gone before cleanup, because any uncommitted work in it is lost.

## Step 9: Summary

Report a one-table summary of everything shipped this invocation:

| Branch | PR | Verify | Docs ↔ code | CI | Review | Merge | Local cleanup |
|---|---|---|---|---|---|---|---|
| fix/foo | #42 | PASS | COVERED | ✓ | APPROVE | merged | branch+worktree removed |

A run whose watch still runs reports `watching` in the Merge column, and reminds the user to keep the session open. A PR handed to `/steward` reports `handed to /steward`, with the two lines to type.

## Rules

- Never push to `main` directly. Never force-push to `main`.
- `dev` (or the default base) accepts direct commits only for genuine hotfixes where the PR-review loop is inappropriate — rare.
- Never skip hooks (`--no-verify`), bypass signing, or amend after a hook failure.
- Always `git add` specific files, never `-A` / `-.` — those grab files that belong to the next group.
- CD to production happens when the base branch merges into `main` via a separate PR — that's a different land run. A project whose releases have their own rules (who reviews, tags, reverts) states them in its shipping policy; follow that for a release or a revert, never Steps 4–7 as written. Under the default policy a release is that separate run through the same steps (Step 0, "A release (state R)"), with `main` as the base and the release source as the head, and two differences, so the source is never deleted: Step 7 merges without `--delete-branch`, and Step 8 doesn't run.
- A fix found during a release (state R) goes through its own PR into the release's source branch, never a direct commit to the source branch, hotfix or not. The release run then resumes from the updated source: fetch it and pull the checked-out `<source>` again, so the release PR's diff, review, verification and checks cover the new head.

## Integration with superpowers skills

| Superpowers skill | How land interacts |
|---|---|
| `using-git-worktrees` | Step 2 detects and reuses the worktree's branch; Step 8 removes the worktree after merge. |
| `finishing-a-development-branch` | Steps 7 + 8 inline that skill's Option 1 cleanup. State A covers the "push + create PR" path (Option 2). State B is the explicit resume-point when that skill has already completed Option 2 and handed off. |
| `requesting-code-review` | Step 4 owns review dispatch; review is mandatory before every merge. Timing follows CI coupling (Step 4): pre-push when CI runs on push, post-push (free) when CI is gated pre-merge. One primary reviewer per change set — the CodeRabbit CLI run inline (not the `coderabbit:code-reviewer` subagent, which can summarise a rate-limit abort into a false APPROVE); a same-model Claude reviewer is only the degraded fallback. |
| `receiving-code-review` | Applied in Step 4 when consuming the reviewer's verdict: verify before implementing, push back with reasoning, no performative language. |
| `verification-before-completion` | Step 3 (local tests + lint before push), Step 3b (a fresh verifier drives the change in the real app, with the repo's `verify-<app>` skill, generated by pstack's `create-verification-skill`, when it has one), Step 6 (CI green before merge), Step 8 (safe-delete refusal treated as a real signal, not friction). |

These skills are complementary, not redundant: superpowers covers the local dev loop and the "implementation complete, what next" decision point; land covers everything downstream of that — the remote PR lifecycle and the loop-closing local cleanup.

Claude Code's built-in commands:

| Command | How land interacts |
|---|---|
| `/steward` | An option the user can type in place of land's own watch (Step 6). Only the user can start it, it skips the repo's hooks, and it never merges, so land's watch is the default. Land comes back at Step 7 to merge. `references/steward.md` is the repo instruction file that makes it fix findings land's way. |
| `/ship` | Not used. It reviews with one same-model `/code-review` and has no verification, docs or policy gate. A user who types it instead of `/land` skips those gates; if they then run `/land`, Step 0 resumes the PR and Step 7 holds the merge until the gates are met. |
| `/code-review` | Not land's reviewer: the CodeRabbit CLI is (Step 4). `/code-review` is a same-model Claude reviewer, so it is the degraded fallback at most. |

The PR description (Steps 3c and 5) draws on, and is read through, these xl-skills skills:

- `grill-into-design` writes the spec's intent and grill record, which the description lifts.
- `adversarial-review` leaves a review log beside the spec, which the description links.
- `handover` and `execute-phased-plan` keep the decision log, whose reviewer-relevant rows Step 3c copies into the repo docs.
- On the reviewer's side, `review-focus` reads the PR: it runs the docs ↔ code check itself on the PR as it is, and turns the description into a numbered guide.
