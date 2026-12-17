---
name: "implement-phase"
description: "Execute one feature phase task-by-task — one verified commit per task, gated locally by an independent reviewer, a test-integrity check and an integrated smoke drive, then a single push opens a small draft PR. Lane-agnostic: runs any phased tasks.md (light or heavy planning lane). Halts at the phase boundary for human review."
argument-hint: "[phase-or-user-story-id]  (empty = first phase with unchecked tasks)"
compatibility: "Requires gh CLI, a project pipeline profile (.claude/pipeline.md), a dev stack per the profile for the smoke gate (optional), and Ruby for the status tools"
user-invocable: true
disable-model-invocation: false
---

# /implement-phase

`/implement-phase` (`/gated-pipeline:implement-phase`). Execute a single phase from the current feature's `tasks.md` with strict
one-commit-per-task discipline. Commits accumulate **locally** through the phase;
once every task is done, the **local gate sequence (§4)** reviews the assembled
phase diff, checks test integrity, and smoke-drives the real app — fixing any
blocker BEFORE the first push. Only then does a single push open a small draft PR.
After the push it confirms CI is green, fixes failures it introduced, marks the
phase PR ready, and **stops at the phase boundary** — it never starts the next phase.

This runner is **lane-agnostic**: it executes any phased `tasks.md`, from the light
(Plan Mode) lane or the heavy (Spec Kit) lane. It needs only `tasks.md` + `plan.md`
in the feature dir; richer artifacts (`spec.md`, `contracts/`, …) are heavy-lane
extras it uses when present.

`$ARGUMENTS` (optional): a phase / user-story identifier (e.g. `US2` or a phase
heading). If empty, operate on the first phase that still has incomplete tasks.

**Read `.claude/pipeline.md` (the pipeline profile) first.** If it's missing, stop
and tell the user to copy the plugin's `templates/pipeline.md` there. Every
project-specific command, path and rule below comes from it.

## Tooling (which tool does what, and why)
- **File reads/writes** (including editing `tasks.md`): the native Read/Write/Edit
  tools, or Bash where that's shorter. Search content with `grep -r` / `rg`.
- **PR creation and review** (open the draft PR, read state, flip ready): `gh`
  (a GitHub MCP server, if you have one, works too and returns structured data).
- **Local git** (`add` / `commit` / `push`), the **verification command**, and this
  skill's `scripts/` (`${CLAUDE_SKILL_DIR}/scripts/`): raw Bash. An API-based GitHub
  tool cannot push local commits (it creates API commits divorced from the working
  tree), so the commit/push loop stays on local git.

## 0. Safety constraints (apply throughout)
- Push ONLY to the resolved work branch. Before any push, confirm it is NOT the
  default branch; in the INTEGRATION model additionally confirm it is not the
  `feature/*` integration branch. If either holds, STOP and report.
- **Push happens ONCE per phase (§5), after the §4 gate sequence is clean — never
  per task.** Unreviewed code must not reach the remote. (CI-fix commits in §6 are
  the only post-push exception.)
- NEVER force-push. NEVER perform destructive git operations. Also hard-blocked by
  `permissions.deny` as defense in depth — do not work around a denied command.
- One commit per task, except where `tasks.md` tags a **coupled group** (see §3.5).
- A commit happens ONLY after that task's verification passes. A failing task must
  never produce a commit.
- The PR draft→ready decision is governed by §7. Never flip a PR ready mid-fix-loop.
- Stop immediately on any blocker, ambiguous or unsafe instruction, or verification
  failure.

## 1. Setup
**Read `reference/branching-models.md` NOW** — it resolves the feature slug, the
branching model, the work branch, and the PR base. Everything below depends on that
resolution. Record the chosen model and PR base for the §7 summary.

- **FEATURE_DIR** = `specs/<slug>/` for the resolved slug. Use absolute paths.
  (Optional heavy-lane convenience: if `.specify/scripts/bash/check-prerequisites.sh`
  exists you may run it `--json`; its absence is not an error.)
- Read from FEATURE_DIR: `tasks.md` (required), `plan.md` (required),
  `acceptance.feature` (required for plans made since it was introduced; an older
  feature without one falls back to `spec.md`/`plan.md` for acceptance).
  Read if present: `design.md`, `spec.md`, `data-model.md`, `contracts/`,
  `research.md`, `quickstart.md`.
  The approved `plan_revision` (in `claude-status`) must be the latest rendered
  revision (`claude-status` warns when it isn't; one listed in
  `plan-review/revisions.json` without a snapshot doesn't count); if a later
  revision exists unapproved, STOP and send
  the human to `/plan-issue <issue#> revise` to approve it.
- **Preflight (STOP on any failure):**
  - Working tree is clean. A dirty tree from a half-finished task silently rides into
    the next task's commit and breaks the one-commit-per-task invariant.
  - The resolved work branch matches the model chosen above.
  - Local commits and `tasks.md` checkmarks agree. If a task is `[x]` with no commit
    referencing its ID (or vice versa), STOP and report the mismatch rather than
    guessing which is true.
- **Select the target phase — from PR merge state, not checkboxes alone.** In the
  integration model each phase branch carries independent checkbox state, so an
  on-branch `tasks.md` can show a phase unchecked after it has already merged.
  Resolve in this order:
  1. If `$ARGUMENTS` names a phase / user story, select it.
  2. Else determine which phases have already landed on the integration branch —
     via `gh pr list --base feature/<slug> --state merged`
     plus `git log feature/<slug>` — and select the first phase NOT yet merged.
  3. Fall back to "first phase with unchecked tasks" only when no integration branch
     exists (single-phase / legacy models).
  If steps 2 and 3 disagree, STOP and surface both readings.
- Extract that phase's tasks in dependency order. Run them sequentially even if
  marked `[P]`. Skip tasks already checked off AND already committed.
- Identify the verification command(s) — the suite plus linters that define "green".
  Start from the profile's **Commands → Fast verification** (per task, `{files}` =
  the test files touched) and **Commands → Lint changed files**, prefixed with
  **Commands → Run a command inside the stack** when that entry isn't `none`. If
  neither the profile nor `plan.md` gives one, STOP and ask.
- **Resolve BASE_URL once and pass the FULL URL to every subagent.** Run the
  profile's **Commands → Resolve the app's base URL** from the worktree root and
  record the URL it prints. When parallel worktrees each run their own stack, each
  answers on a DIFFERENT port, so a hard-coded port is NOT a safe default. Include
  BASE_URL verbatim in every `task-implementer` / visual-gate / smoke dispatch that
  reaches the running app. A hard-coded port in a worktree whose stack listens on
  another one silently drives *another worktree's* stack, so the gate asserts against
  code you never changed. (Commands run INSIDE the stack, via the profile's **Commands
  → Run a command inside the stack** prefix, use the stack's internal address, not
  BASE_URL.) If the stack isn't up, boot it with the profile's **Commands → Boot**
  entry; if that is `none`, the smoke gate is skipped (say so in the summary).
- **Open telemetry (do this before the task loop):**
  `${CLAUDE_SKILL_DIR}/scripts/emit-telemetry.sh --slug <slug> --event phase_start --detail "<phase title>"`
  This is an explicit emission, not a hook side-effect — see §7's assertion.
- **UI phase?** If the profile's **UI → Component preview URL** is not `none` and the
  phase's tasks add or change UI components, views, or component previews, this is a
  UI phase: the per-task visual gate applies (§3 step 3). If the feature carries a
  design handoff (e.g. `specs/<slug>/design/`), read it once before the task loop
  (§2). If the preview URL is `none`, there is no visual gate; say so in the summary.

## 2. Set up the phase branch (local only — no push, no PR yet)
Follow the work-branch setup for the model resolved in §1 (see
`reference/branching-models.md` → "Branch setup"). Do NOT push and do NOT open a PR
here — that happens once, in §5, after the gate sequence. (Resume note: an existing
PR for this work branch from a prior partial run is fine; §5 reuses it.)

**(UI phase with a design handoff only) Read the design once.** Before the task loop,
read the feature's design files and note, per component, the markup, styles, palette
and any reference screenshots the tasks must match. Hand that reference — the real
design, NOT a generic component block — to every component task's
`task-implementer`, and use it as the comparison target for the per-task visual gate.
Skip for non-UI phases.

## 3. Per-task loop (commit locally — do NOT push)
For each remaining task in the phase, in order:

1. **Implement (fresh context).** Dispatch the `task-implementer` subagent
   (`subagent_type: "gated-pipeline:task-implementer"`) with: the
   single task's ID, description, and target file path(s); the `@AC-<n>` scenarios
   it serves, quoted from `acceptance.feature`; pointers to `plan.md` / `design.md` /
   `spec.md` and any relevant `contracts/` or `data-model.md`; `BASE_URL` if it needs
   the running app; and the verification command(s) for self-check. It writes the
   files and returns a summary ("verified green") or a **blocked** report. Fresh
   context per task prevents phase-long bloat.
   - If **blocked** (ambiguous, under-specified, unsafe, or it could not reach green
     within its retry budget): treat exactly like a RED verification below.

2. **Verify green (authoritative).** Re-run the verification command(s) (local Bash).
   The subagent's self-check is advisory; this run guards the commit.
   - If RED: do NOT commit. Record the failure reason and failing task ID under that
     task in `tasks.md`, emit
     `${CLAUDE_SKILL_DIR}/scripts/emit-telemetry.sh --slug <slug> --event task_blocked --detail "<TID>: <reason>"`,
     then STOP and surface the task ID + a short error summary. Local changes stay
     uncommitted for the human.
   - If GREEN: continue.

3. **Visual gate (UI/component tasks only).** For any task adding or changing a UI
   component, view, or component preview, run the per-task visual gate from the
   profile's **UI** section on the changed preview(s) BEFORE committing — the visual
   counterpart to step 2. See `reference/smoke-gate.md` → "Per-task visual gate" for
   the BLANK/DIFF criteria, the UI-rules check, and the screenshot-output trap. A
   BLANK or DIFF result is treated EXACTLY like a RED verification. Non-UI tasks skip
   this step, and so does every task when the profile's **UI → Component preview URL**
   is `none`.

4. **Mark complete.** Check the task off in `tasks.md` (`- [x] T0NN ...`).

5. **Commit (one per task) — LOCAL only.** Stage the task's changes AND the `tasks.md`
   checkmark together: `git commit -m "<type>(<scope>): <task summary> [T0NN]"`.
   Do NOT push.

6. **Record any deviation.** If what shipped differs from what the task specified
   (a rename, a different file, an approach change), append a `→ Deviation:` line to
   that task's bullet in `tasks.md`. This is the retrospective's only
   record of in-flight drift.

7. Continue to the next task.

### 3.5 Coupled task groups
"One commit per task" is really "one commit per coupled green-able unit." When an
implementation change and the tests asserting it must change in lockstep to stay green
(e.g. a redirect swap plus its request-spec assertions), no ordering of separate
commits keeps each green. If `tasks.md` tags a group as coupled, expect and produce a
SINGLE commit naming every task ID in the group (`[T001,T002,T003]`) — that is
compliance, not a discipline violation. If you discover coupling that `tasks.md` did
not tag, commit the group as one and note the coupling under those tasks.

## 4. Local gate sequence (ALL must pass before any push)
Every task in the phase is now committed locally and green. Review the assembled
phase as one unit — the author (`task-implementer`) must never be the reviewer.

**Read `reference/review-gate.md` NOW** and run its five gates in order: size check →
independent review + plan conformance → test integrity → shared-surface spec
expansion → integrated smoke (which defers to `reference/smoke-gate.md`).

Fix every blocker as its OWN commit under §3 discipline, re-run verification, and
re-gate. Do NOT push with an open blocker. Only when all five are clean do you
proceed to §5.

## 5. Push and open the draft PR (single push, after the gate sequence)
- Confirm you are on the resolved work branch and that §0's push constraints hold.
- **Scope-drift check (STOP on drift).** Diff the phase against the PR base and
  confirm EVERY changed path maps to a task in THIS feature's `tasks.md`/`plan.md`.
  An unrelated fix — however small, however tempting mid-flow — bypasses plan,
  adversary and phase gates and rides into the deploy PR. If any file is foreign to
  this feature's declared scope, STOP and surface it with a split-vs-keep choice:
  move it to its own branch (`/quick` (`/gated-pipeline:quick`) or a new issue), or record an explicit
  maintainer decision to keep it. Do not push an un-adjudicated foreign change.
  This check lives HERE because `/wrap-up` (`/gated-pipeline:wrap-up`) structurally cannot see phase PRs.
- Check for an existing open PR for the work branch (`gh pr list --head <work-branch>`).
- Push the work branch ONCE: `git push -u origin <work-branch>`.
- If NO open PR exists, open a **DRAFT** PR (`gh pr create --draft`,
  **`--base` = the resolved PR base**), title = the phase / user-story title (in the
  single-phase model, the feature title), body = links to `plan.md` (and `spec.md`
  if present), a checklist of this phase's task IDs, and a one-line note that the
  phase passed the local gate sequence. If an open PR exists, reuse it — the push
  updates it (idempotent resume).
- Emit: `${CLAUDE_SKILL_DIR}/scripts/emit-telemetry.sh --slug <slug> --event phase_pushed --detail "<pr-url>"`

## 6. Verify CI and fix failures (before summarizing)
**Read `reference/ci-fix-loop.md`** and follow it: poll to terminal state, diagnose
from `gh run view --log-failed`, fix under per-task discipline, push, re-poll. Its
stop conditions (pre-existing red, flaky, infra, ~3 attempts on one check) tell you
when to surface rather than spin. Do this BEFORE the closing summary so "phase
complete" reflects CI reality, not just local gates.

## 7. Halt at the phase boundary
After the phase is pushed (§5) AND CI is green (or a remaining red is a surfaced
known-red per §6):

- **Close telemetry, and ASSERT it landed:**
  `${CLAUDE_SKILL_DIR}/scripts/emit-telemetry.sh --slug <slug> --event phase_complete --detail "<summary>" --regen --assert`
  The `--assert` exits non-zero if this run left no events or `status.json` is stale.
  **A gate that cannot prove it produced output is not a gate** — telemetry that relies
  on hooks breaks silently, because hook failures are invisible by design. If the assertion fails, say so in the summary and state that the
  retrospective will be blind to this phase; do not report success over a silent no-op.
  Note also that a *denied* tool call is not a *failed* one: if any step's tooling was
  auto-denied by the permission allowlist, surface the denial explicitly.
- **State this phase's outcome as fact** (alongside the telemetry above — that
  records that work *happened*; this records *what it concluded*):
  ```bash
  claude-state --slug <slug> --gate phase-<N> --assert \
    --json '{"title":"<phase title>","tasks":{"total":<n>,"done":<n>},
             "pr":{"number":<n>,"url":"<url>"},"ci":"<green|known-red>",
             "gates":{"size":{"impl_lines":<n>,"spec_lines":<n>,"override":<true|false>}},
             "deviations":<n>}'
  ```
  Record any gate override HERE as well as in `tasks.md`. An override that lands
  only in PR prose leaves no artifact to say a ceiling was raised or on what number
  the decision was made.
- Do NOT start the next phase.
- **Flip the PR draft/ready per the branching model** — see
  `reference/branching-models.md` → "Draft/ready decision".
- **Output the closing summary** — three sections, in order, per
  `reference/summary-format.md` (phase result → UAT → feature status table). Read that
  file for the required tags, the known-red rule, and the table format.
- End the turn.
