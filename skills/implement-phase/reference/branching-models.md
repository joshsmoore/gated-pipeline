# Branching models — resolve FIRST

Picks the work branch and the PR base, and keeps the default branch deploy-safe.
Resolve the default branch once from the profile's **Branching → Default branch**
(cross-check with `gh repo view --json defaultBranchRef -q .defaultBranchRef.name`;
if they disagree, STOP and ask). Resolve the phase size target and hard limit from
**Branching → Phase size target / Phase size hard limit** (defaults 300 / 400 net
reviewable lines); "TARGET" and "LIMIT" below mean those values.

## Resolve the feature slug + branches (deterministic — handle phase branches)
- On a `phase/<slug>-p<N>` branch → feature slug = `<slug>` (strip the `-p<N>`
  suffix); integration branch = `feature/<slug>`.
- On a `feature/<slug>` branch → feature slug = `<slug>`; you are ON that branch. In
  the integration model it is the integration branch and you cut the next phase branch
  from its tip; in the single-phase model you work on it directly.
- Else if `$ARGUMENTS` names a feature → use it; integration branch = `feature/<slug>`.
- Else (on the default branch, or an unrelated branch with no `$ARGUMENTS`) → STOP and
  ask which feature to run. Do NOT guess a slug from an unrelated branch name.
- `FEATURE_DIR` = `specs/<slug>/`.

## Count the phases in `tasks.md` FIRST
The number of distinct phase headings (`## Phase …` / user-story headings) that
contain task lines. This drives the choice below.

## Pick the model (check in order; first match wins)

**Single-phase model — trivial features (`tasks.md` has just ONE phase).**
Use when the whole task list is a single phase (one heading, or a flat list with none)
AND a `feature/<slug>` branch exists (the one `/plan-issue`
(`/gated-pipeline:plan-issue`) cut off the default branch). There is nothing to integrate across phases, so the integration-branch
indirection adds no value: work **directly on `feature/<slug>`** — do NOT cut a
`phase/*` branch — and the **PR base is the default branch**. This runner opens the
single `feature/<slug> → default` PR itself (draft in §5, flipped ready when green in
§7). This is the ONE case where the runner opens a PR against the default branch,
because the feature is itself a single self-contained ~TARGET-line review unit with no
separate integration step. **Takes precedence over the integration model below even
though a `feature/<slug>` branch exists.** If the single phase is projected past LIMIT
net reviewable lines, STOP and flag it for re-splitting — the integration model then
applies instead.

**Integration model — multi-phase (set up by `/plan-issue`).**
Use when `tasks.md` has TWO OR MORE phases AND a `feature/<slug>` integration branch
EXISTS (local or remote) — i.e. you're on it, or on a `phase/<slug>-p<N>` cut from it.
The integration branch is the **PR base**; each phase runs on its OWN
`phase/<slug>-p<N>` cut from the integration tip; its draft PR targets the
**integration branch — never the default branch**. The default branch never receives a
phase PR (branch protection blocks it anyway). Phase size target **~TARGET net reviewable
lines** (≤ LIMIT, else STOP and flag for re-splitting) — §4's first gate measures this.

**Legacy model — in-flight features started before this scheme.**
Use when there is NO `feature/<slug>` integration branch and you're on a plain feature
branch with an existing open PR against the default branch: one branch, one PR against
default, reused across phases. Do not retroactively restructure an in-flight feature.

Record the chosen model and the resolved PR base in the §7 summary.

## Branch setup (§2)

- **Single-phase:** `git checkout feature/<slug> && git pull`. Do NOT cut a `phase/*`
  branch. Work branch = `feature/<slug>`; PR base = the default branch. Confirm the
  work branch is not the default branch.
- **Integration:** cut this phase's branch off the integration tip. Prefer the REMOTE
  tip — the local `feature/<slug>` ref goes stale after each squash-merge, which makes
  `git pull --ff-only` and `git diff feature...HEAD` misbehave:
  `git fetch origin && git checkout -B phase/<slug>-p<N> origin/feature/<slug>`
  PR base = the integration branch.
- **Legacy:** stay on the existing feature branch; PR base = the default branch.
  Confirm the work branch is not the default branch.

## Push targets (§0 restated per model)
Push ONLY to the work branch: the `phase/<slug>-p<N>` branch in the integration model,
or `feature/<slug>` in the single-phase and legacy models. In the INTEGRATION model,
pushing the `feature/*` integration branch directly is forbidden — you push phase
branches and let merges move it. In the single-phase model, pushing `feature/<slug>` IS
correct: it is the work branch, not an integration target.

A phase PR's base is NEVER the default branch in the integration model — the only PR
targeting the default branch there is the final integration→default PR, which the
HUMAN opens. In the single-phase and legacy models there is no integration branch, so
the runner's one PR targets the default branch directly — intended, not a violation.

## Draft/ready decision (§7)

- **Single-phase:** the one `feature/<slug> → default` PR IS the whole feature. When CI
  is green, mark it **ready for review** (`gh pr ready`). Known-red per §6 → leave draft
  and explain why. Merging it is the single deploy and is the human's action. Do NOT
  open any other PR. (If CI runs a review action on ready-for-review, marking ready triggers it.)
- **Integration:** each phase PR targets the integration branch and is a self-contained
  ~TARGET-line review unit. When THIS phase's CI is green, mark its phase PR **ready for
  review** (known-red → leave draft, explain why). If CI runs a review action on
  ready-for-review, marking ready triggers it to post its independent review. The human reviews and merges
  this phase PR into the integration branch, then re-invokes the runner for the next
  phase. Do NOT open or touch the final integration→default PR — that single deploy is
  the human's action once every phase is merged.
- **Legacy:** if ANY other phase in `tasks.md` still has unchecked tasks, leave the
  (default-targeted) PR in draft. Only if this is the LAST phase AND CI is green, mark
  it **ready for review**.

## Verifying a gate actually posted
If the project's CI runs a review action (e.g. `/code-review`) when a PR is marked
ready, that job can exit green
while posting zero comments, because its `gh pr comment` calls were auto-denied by the
project allowlist — and nobody notices for many runs. **A denied tool is not
a failed job.** When you flip a PR ready, note in the summary that the CI review is
expected to post, and if a later run shows no comment, treat the missing artifact — not
the green check — as the signal.
