# xl-skills docs index

A map of the decisions, reports and method documents for the skills in this repo. Each skill's own behaviour lives in `skills/<name>/SKILL.md`; this folder records how and why the skills changed.

These docs start on 2026-11-13. For earlier changes, see the git log and the merged PRs.

## Methodology

- [Refinement log](methodology/refinement-log.md): dated entries, one per skill refinement. Each records what prompted it, the evidence, what changed, what was considered and rejected, and what the pass caught.

## Reports

- [reports/2026-11-17-pstack-overlap.md](reports/2026-11-17-pstack-overlap.md): pstack skills that resemble xl-skills ones, with pros and cons of each pair and what was wired in, adapted or left alone.

## Upstream

- [upstream.md](upstream.md): skills from elsewhere that these skills use (poteto's pstack, installed as a plugin and pinned), how they are started, and the rule for depending on them. Also: this repo is upstream of the Concord delivery kit (delivery-guardrail).

## Decisions

| Date | Skill | Decision | Where |
|---|---|---|---|
| 2026-12-26 | land, handover, execute-phased-plan, boil-the-ocean, grill-into-design | pstack's formal verification pair is wired into `land` Step 3b: an existing check is rerun when its code changes, and a new one is only offered. The repo's `verify-<app>` skill is also used during the work, not only at the gate. Formal skills are named `formal-<area>` so they can't satisfy the app gate | [refinement log](methodology/refinement-log.md) |
| 2026-12-05 | land | When the user chooses `/steward`, a behavior-changing fix it pushes goes out before Step 3b and is verified at Step 7, before the merge (or the user's explicit go-ahead to skip it, which Step 7 accepts for any PR). Accepted: the gate is at the merge, and stopping the watch for each fix would take away the reason to choose it (issue #58) | [refinement log](methodology/refinement-log.md) |
| 2026-12-05 | land | Land watches the PR itself after the push and merges when the gates pass, because Claude can't start `/steward` and the user wanted no manual step. A background `gh` poll (`scripts/pr_watch.sh`) wakes Claude only on events. `/steward` stays an option the user can type. | [refinement log](methodology/refinement-log.md), [pr_watch.sh](../skills/land/scripts/pr_watch.sh) |
| 2026-12-05 | land (was ship) | Claude Code reserved the name `ship`, so the skill is now `land`. It keeps its gates before the push and the merge after it, and hands the wait between to the built-in `/steward` watch, with an instruction file that makes the watch fix findings the same way. | [refinement log](methodology/refinement-log.md), [steward.md](../skills/land/references/steward.md) |
| 2026-11-21 | ship, review-focus | `ship` names the host from the remote and has an Azure DevOps commands reference; it reads a project's shipping policy (a plugin's `ship-policy` skill whose `Applies to:` line matches the repository, `docs/ship-policy.md` or a `CLAUDE.md` section), which wins where it differs, and otherwise a default policy that states the skill's own defaults and doubles as the template ([default-policy.md](../skills/land/references/default-policy.md)). The Concord delivery kit now installs these skills at a pinned commit instead of copying them | [refinement-log.md](methodology/refinement-log.md) |
| 2026-11-20 | ship, review-focus | The review loop stops after three rounds: from round 3 only defects a user would hit in normal use are fixed, and the rest are declined or filed. What long loops over-hardened is cut back: extra docs ↔ code reruns, repeated CodeRabbit notes, and `pstack-pin.sh`'s lock, branch-ref and plugin-restore code | [refinement log](methodology/refinement-log.md#2026-11-20--the-review-loop-stops-after-three-rounds-and-what-it-over-hardened-is-cut-back) |
| 2026-11-19 | ship, grill-into-design, review-focus | The PR description is written for the teammate who approves it without reading all the code. It surfaces the docs' decisions, links the docs at the head commit, and carries a docs ↔ code check by a fresh agent (`ship` Step 3c), so approving the docs approves the code. `grill-into-design` keeps a grill record in the spec, and `review-focus` covers the reviewer's side | [refinement log](methodology/refinement-log.md#2026-11-19--the-pr-description-is-written-for-a-reviewer-who-approves-the-docs-not-the-code), [template](../skills/land/references/pr-description.md) |
| 2026-11-19 | ship | pstack is pinned to a reviewed commit instead of auto-updating. A session-start check says what's new upstream and asks before moving the pin (`pstack-pin.sh`). xl-skills itself stays unpinned | [refinement log](methodology/refinement-log.md#2026-11-19--pstack-is-pinned-a-new-session-says-whats-new-and-asks-before-moving-the-pin), [upstream.md](upstream.md) |
| 2026-11-17 | ship, handover, execute-phased-plan, summarise-session, adversarial-review | Wire in pstack where it fills a gap and leave the overlapping xl-skills skills in charge. Decision log (`show-me-your-work`) for multi-phase and unattended runs; claimed numbers checked at the verification gate; `blast-radius` offered at review; `reflect`'s filters and `interrogate`'s proof-by-run taken in xl-skills' own words; `ketchup` and `sharpen` not wired | [report](reports/2026-11-17-pstack-overlap.md), [refinement log](methodology/refinement-log.md#2026-11-17--wiring-in-the-rest-of-pstack-where-it-fills-a-gap) |
| 2026-11-17 | ship, summarise-session | poteto's pstack is installed as a plugin (auto-update, pinned from 2026-11-19) instead of copied. `ship` gains a verification gate (Step 3b), where a fresh agent drives the change in the real app, using pstack's `create-verification-skill`. `summarise-session` offers pstack's `correct` for repeated corrections. xl-skills holds the all-project version; delivery-guardrail adapts it | [refinement log, 2026-11-17](methodology/refinement-log.md#2026-11-17--potetos-pstack-as-a-plugin-ship-gains-a-verification-gate), [upstream.md](upstream.md) |
| 2026-11-13 | handover, pickup | Size the orchestrator to the phase's shape (`sonnet` for well-scoped, `opus` by default, `fable` for the hardest) and recommend an effort level; subagents escalate by verification, then effort, then tier | [refinement log, 2026-11-13](methodology/refinement-log.md#2026-11-13--handover-follows-anthropics-model-selection-guidance) |
