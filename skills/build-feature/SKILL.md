---
name: "build-feature"
description: "Build an approved SKELETON-lane feature in one branch and one PR. Stops twice for the human's architecture review: on the skeleton, then on the PR with metrics. Between the stops it builds until the project's quality gate is green, then runs the local gates (code review, test integrity, shared-surface specs, smoke) without being asked. The default build path; /implement-phase remains for phased lanes."
argument-hint: "[fix]  (empty = next step from the feature's state; fix = apply QA blockers)"
compatibility: "Requires gh, a dev stack bootable per the project's .claude/pipeline.md profile, and Ruby for the claude-status / claude-state tools. Architecture-review tooling is optional (named in the profile)."
user-invocable: true
disable-model-invocation: false
---

# /build-feature

`/build-feature` (`/gated-pipeline:build-feature`) runs from the feature
worktree that `/plan-issue` set up, after the plan is approved. The human reviews
architecture and metrics, not every line, so the gates below carry the weight the
line review used to. Do not drop one to save time.

Read `.claude/pipeline.md` (the pipeline profile). If it's missing, stop and tell
the user to copy the plugin's `templates/pipeline.md` there. Below, "the quality
gate" means the profile's **Commands → Quality gate**; if that is `none`, it means
the **Full test suite** plus **Lint changed files** (each prefixed with **Run a
command inside the stack** when that is set).

**What each gate can and can't see:**
- The quality gate proves the code you wrote is pinned by specs. It cannot notice
  code that is missing, and it usually scores no CSS, templates or front-end JS.
- The independent review finds what should exist and doesn't. In practice it finds
  real bugs after the metrics are already green.
- The profile's **UI** visual gate, front-end unit tests and QA are the real gates
  for visual and JS work.

## 1. Preconditions (STOP if unmet)
- On `feature/<NNN>-<slug>`, in its worktree, working tree clean.
- `specs/<NNN>-<slug>/plan.md` exists and `claude-status <slug>` shows the lane
  as SKELETON with approval recorded.
- Stack is up (the profile's **Commands → Boot the dev stack**). Resolve the URL
  with **Commands → Resolve the app's base URL**; never assume a fixed port. If Boot
  is `none`, say so: the Gate 5 smoke drive will be skipped.

If the plan has a spike, do it first, timeboxed, and write the result into `plan.md`.
A failed spike changes the plan: STOP and tell the human.

## 2. Skeleton, then Stop A
Skip this section if the plan says `Stop A: skip` (no new classes), and state the
skeleton gate as `{"skipped":true}`.

1. Commit the skeleton locally: every class in the architecture table with its real
   name and signatures, empty bodies, and the migrations. Do not push it: without
   specs it fails the coverage gate.
2. Run the profile's **Architecture review → Skeleton review command** from the
   worktree and check it shows no layering violations against the **Layering
   policy**. If the command is `none`, check the skeleton diff yourself against the
   plan's layer list: nothing inner names an outer class.
3. **STOP A.** Ask the human to review it (in that tool, or the skeleton diff and
   the plan's layer list when it is `none`), listing the plan's open design points.
   End the turn.

On approval, record it, then continue. If the review changed the architecture,
update the plan's table first.
```bash
claude-state --slug <NNN>-<slug> --gate skeleton --assert \
  --json '{"approval":{"recorded":true,"at":"<iso8601>","by":"maintainer"}}'
```

## 3. Build straight through
Build in the plan's commit order without stopping to ask, one commit per layer with
its specs (implementation and specs never in separate commits).

- Put every decision in a layer the quality gate measures (typically models,
  business-logic objects, services, jobs). Views, components and controllers are
  often unmeasured, so one that grows a conditional is a smell; push it down.
- New UI follows the profile's **UI** rules and **Project rules** (for example, a
  rule that UI primitives come only from a provided design-system source: if the
  source markup is missing, ask for it rather than inventing it). When the profile's
  **UI → Component preview URL** is set, new components get previews and go through
  the per-task visual gate; skip that when it is `none`.
- Loop on the quality gate until green. Fix a limit by restructuring; adding a
  lint disable needs the human's approval.
- If the quality gate reports duplication pairs touching new code, make a one-line
  keep-or-extract call per pair.
- If the quality gate reports files it could not measure (no spec at the
  conventional path, so no mutation or similar score), name those in the PR body;
  that code has coverage only.

A structural change discovered here (a new layer, a moved responsibility, a changed
job, message or public signature) goes in the final report and the PR body, not
silently into the diff.

## 4. Local gates, without being asked
Read `${CLAUDE_PLUGIN_ROOT}/skills/implement-phase/reference/review-gate.md`. Run its
gates 2 to 5 against `git diff origin/<default>...HEAD`, where `<default>` is the
profile's **Branching → Default branch**. Gate 1's phase-size check does not apply.
Gate 3's script is
`${CLAUDE_PLUGIN_ROOT}/skills/implement-phase/scripts/check-test-integrity.sh origin/<default>`.
Fix each blocker as its own commit with its specs, and re-run the quality gate
afterwards.

For Gate 2, run `/code-review high` (Claude Code's built-in review skill) with the
plan as intent, and tell the reviewer to look specifically for **missing code**,
which the metrics can't see:
- failure paths: what the user sees when a job, a broadcast or an external call fails
- ordering and races: between a broadcast and a job, and between concurrent requests
- values crossing a boundary: arguments dropped on the way through a job, and types
  stored in serialized/JSON columns
- states the screen can reach: empty, repeated action, action without its precondition

Decide every finding: fix it, or keep the code with a reason. Count them for §5.

## 5. Push, PR, CI
1. Quality gate green, then push and open a **draft** PR to the default branch. The
   body has: what it does, the architecture, the metrics, a duplication table (if the
   gate reports one), the review findings (fixed and kept, with reasons), changes
   outside the new area, and prod steps.
2. Every prod step is checked, not assumed. If a step depends on a record, say how
   to confirm it exists and is linked as the step needs.
3. Fix CI (`${CLAUDE_PLUGIN_ROOT}/skills/implement-phase/reference/ci-fix-loop.md`),
   then flip to ready. A green status on an automated review check is not a review:
   confirm its comments actually exist before counting it.
4. State the facts:
```bash
claude-state --slug <NNN>-<slug> --gate build --assert \
  --json '{"pr":{"number":<n>,"url":"<url>"},"ci":"green",
           "metrics":{"mutants_survived":0,"uncovered_changed_lines":0,"not_mutated":<n>},
           "review":{"findings":<n>,"fixed":<n>,"kept":<n>,"missing_code":<n>},
           "structural_changes":<n>}'
```
Fill the `metrics` fields the quality gate reports; omit any it doesn't measure.

## 6. Stop B
**STOP B.** Give the human the profile's **Architecture review → PR review
command** with `{pr}` filled in (or, when it is `none`, the PR diff and the plan's
layer list), the structural changes, and the review findings. Then end the turn.
Next is `/qa-feature`, then `/wrap-up`, and the human merges. QA runs before the
merge because merging deploys.

## `/build-feature fix`
For QA blockers or review requests: read them, fix on the same branch with specs,
re-run §4 on the changed area and the quality gate, push, then ask for `/qa-feature`
again. Add the new review findings to the `build` state.
