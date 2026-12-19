---
description: Close out a feature after /qa-feature passes — open the feature→default-branch PR with an auto-generated body (or update the one /build-feature opened), run a pipeline retrospective, and persist a durable run-record. Two-phase: default opens the PR + records (pre-merge); `--teardown` cleans up the worktree/branch AFTER merge. Never merges (human action) and never force-deletes.
---

# /wrap-up

`/wrap-up` (`/gated-pipeline:wrap-up`) runs AFTER `/qa-feature` returns
READY. It has two phases — **Mode A** (open the PR + capture the record, pre-merge)
and **Mode B** (post-merge teardown) — and it **auto-detects which to run** from
the feature→default-branch PR state, so you just run `/wrap-up`. The split exists
for safety: **never tear down the worktree before the PR is merged** — if review
requests changes you'd lose the place to make them.

Read `.claude/pipeline.md` (the pipeline profile). If it's missing, stop and tell
the user to copy the plugin's `templates/pipeline.md` there. Below, `<default>` is
the profile's **Branching → Default branch** and `<worktrees>` is its **Branching →
Worktree directory**.

`$ARGUMENTS`:
- `[slug]` — optional feature slug/dir; else resolve from the current branch
  (`feature/<NNN>-<slug>`).
- `--teardown` — force Mode B (still guarded by the merged-PR check in B1). Rarely
  needed — auto-detection picks the mode for you.

## Mode detection (run FIRST)

Resolve the feature, then check the feature→`<default>` PR — `gh pr list --head
feature/<NNN>-<slug> --base <default> --state all --json number,state,url` (or a
GitHub MCP) — and route:
- **No such PR yet** → **Mode A** (open it + capture the record).
- **PR exists and is MERGED** → **Mode B** (teardown). Report what you'll remove
  before doing it.
- **PR exists and is OPEN, and `specs/<slug>/run-record.json` is committed** → do NOT
  tear down. Mode A already ran; report the PR URL + that it's awaiting review/merge,
  and STOP. (Refresh the run-record / retrospective only if the user asks.)
- **PR exists and is OPEN, with no run-record** → **Mode A.** `/build-feature` opened
  the PR; the record and retrospective are still to do.
- `--teardown` forces Mode B regardless, but B1's merged check still applies — if
  the PR isn't merged, STOP.

## Tooling
- **File reads + report writes:** the native Read/Write/Edit tools.
- **PR + status:** `gh` (or a GitHub MCP). **Branch/worktree/stack ops:** Bash.
- **Use only the safe variants below** — never `gh pr merge`, `git branch -D`,
  force-push, or `git worktree remove --force`. Nothing local necessarily blocks
  these, so the discipline is yours: if a non-force variant refuses, that refusal
  is the signal — STOP and report, don't escalate to the forcing flag.

---

## MODE A — open or update the PR + capture the record (auto: no run-record yet)

### A1. Preconditions (STOP if unmet)
- **Resolve the feature** dir (`specs/<NNN>-<slug>/`) and confirm the current
  branch is the **feature integration branch** `feature/<NNN>-<slug>`. If on a
  phase branch or the default branch, STOP.
- **QA passed:** `QA-REPORT.md` exists and its verdict is **READY**. If missing or
  BLOCKERS, STOP and tell the human to run/clear `/qa-feature` first.
- **Feature fully assembled — by GIT MERGE STATE, not checkboxes** (same rule as
  `/qa-feature`; a SKELETON feature has no phase branches, so this passes): no open `phase/<NNN>-<slug>-p*` PR targets the feature branch,
  and every phase branch is merged in (`git branch --merged`, `gh pr list --base
  feature/<NNN>-<slug> --state open` empty). STOP and name any stragglers.
- **Clean + pushed:** working tree clean, feature branch up to date with its
  remote. If not, STOP.
- **CI green** on the feature branch head — `gh run list --branch
  feature/<NNN>-<slug>` (or `gh pr checks` once the PR exists). If red/pending,
  report it; ask before opening the PR on a non-green branch.

### A2. Refresh + persist the run-record
- Run `claude-status <slug>` to refresh `specs/<slug>/status/status.{html,json}`
  with live PR/issue state.
- **Durable record:** `status/` is gitignored (regenerated, local). Copy the
  parsed state to a committed file so the record survives teardown: read
  `specs/<slug>/status/status.json` and write `specs/<slug>/run-record.json`
  (this one is NOT gitignored). It is the permanent, AI-reviewable record of this
  run.

### A3. Open the feature→default-branch PR, or update the existing one
- **If `/build-feature` already opened it:** keep its body and add the Verification
  section below, update its Acceptance table with QA's results, and add
  `Closes #<issue>` if missing. Commit the run-record and
  retrospective to the feature branch. Leave its draft/ready state alone.
- **Otherwise,** compose the PR body from the artifacts (do NOT hand-wave — pull real content):
  - **Summary** — from `spec.md`/`plan.md` and the issue title.
  - **Phases** — the phase list + task counts from `tasks.md` (phased lanes).
  - **Verification** — QA verdict (`QA-REPORT.md`) + adversary verdict
    (`orchestration-log.md`), and link the evidence comment on the issue (the
    URL recorded in `QA-REPORT.md`). Screenshots live on the issue, never in the
    PR — do not `git add` anything from the profile's **Evidence** screenshot
    directory.
  - **Acceptance** — the approved plan revision and the plan artifact link (from
    `plan-review/artifact.json`, when there is one), then one row per
    `acceptance.feature` scenario:
    id, name, the spec that proves it, and its QA result (spec and live). Take the
    rows from `QA-REPORT.md`; don't re-derive them.
  - **`Closes #<issue>`** for the feature's issue.
- Create it as a **draft** PR targeting `<default>` (human flips to ready + merges):
  `gh pr create --base <default> --head feature/<NNN>-<slug> --draft --title ... --body-file <tmp>`.
  Do NOT merge — merging is the human's action, by design.

### A4. Pipeline retrospective
- Spawn the **`pipeline-retrospective`** subagent (`subagent_type:
  "gated-pipeline:pipeline-retrospective"`) with the paths to
  `orchestration-log.md`, `tasks.md` (if any), `status/state/`, `status/status.json`, `status/activity.jsonl`,
  `QA-REPORT.md` (+ `plan.md`/`spec.md`, `acceptance.feature`,
  `plan-review/revisions.json`, the issue ref). It writes
  `specs/<slug>/RETROSPECTIVE.md` and returns a short verdict + finding counts.
- Surface its verdict to the human; append its top lessons to a repo-level
  `specs/PIPELINE-LEARNINGS.md` (create if absent) so improvements compound across
  features.

### A5. Report
- Print: PR URL, retrospective verdict + finding counts, and the run-record path.
  Remind the human: **review + merge the PR, then
  run `/wrap-up` again** — it auto-detects the merge and does the teardown (no flag
  needed).

---

## MODE B — post-merge cleanup (auto: PR merged · or forced with `--teardown`)

### B1. Preconditions (STOP if unmet)
- **The feature→default-branch PR is MERGED.** Verify via `gh pr view` (state
  MERGED). If not merged, STOP — teardown is post-merge only. (`git branch -d`
  would also refuse an unmerged branch, but check explicitly and fail clearly.)
- Confirm `run-record.json` + `RETROSPECTIVE.md` are committed (the durable record
  must outlive the worktree). If not, run Mode A2/A4 first.

### B2. Stop the feature's running services
- In the worktree dir, run the profile's **Commands → Stop the dev stack** entry
  (frees whatever port, containers or volumes that stack holds). If it is `none`,
  skip this step and say so.

### B3. Remove the worktree + local branch (safe variants only)
- From the **main checkout** (not inside the worktree): `git worktree remove
  <worktrees>/<NNN>-<slug>` (NON-force — refuses if the worktree is dirty;
  if it refuses, STOP and report rather than forcing).
- `git branch -d feature/<NNN>-<slug>` (NON-force `-d` — refuses if unmerged).
- Leave the **remote** branch to GitHub's auto-delete-on-merge (or the human);
  do not delete remote refs.

### B4. Report
- Confirm what was removed and that the durable record (`run-record.json`,
  `RETROSPECTIVE.md`, the merged PR) persists. Point at `specs/PIPELINE-LEARNINGS.md`.

---

## Notes
- This command **never merges and never force-deletes** — those stay with the human.
- Everything it reads is read-only git +
  `gh`. The only mutations are: open a draft PR, write report files, and (Mode B)
  safe-remove a merged worktree/branch.
