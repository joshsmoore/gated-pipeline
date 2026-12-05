---
description: Adversarially review a plan before implementation — dispatches the plan-adversary subagent to hunt prod-contract bugs (passes locally, breaks in production) and violations of the project's hard rules. Read-only; returns severity-tagged findings.
---

# /review-plan

Run the adversarial plan review (`/review-plan`, `/gated-pipeline:review-plan`)
against a plan, standalone (outside the `/plan-issue` orchestrator). Use this to
attack an existing `plan.md`, a plan you're drafting, or a plan from any other
source before you approve it.

Read `.claude/pipeline.md` (the pipeline profile). If it's missing, stop and tell
the user to copy the plugin's `templates/pipeline.md` there.

`$ARGUMENTS` (optional): what to review.
- A path to a `plan.md` (or a feature dir under `specs/`).
- A feature slug — resolves to `specs/<slug>/plan.md`.
- Empty — review the plan for the current feature (if Spec Kit is installed,
  resolve via `.specify/scripts/bash/check-prerequisites.sh --json` →
  `FEATURE_DIR`; otherwise derive `specs/<NNN>-<slug>/` from the current
  `feature/<NNN>-<slug>` branch), or, if there is no committed plan, the most
  recent plan discussed in this session.

## Steps
1. Resolve the plan to review from `$ARGUMENTS` (see above). If nothing resolves,
   STOP and ask which plan to review.
2. Identify the originating GitHub issue if discoverable (from the plan front
   matter, the feature dir name, or the branch) so the adversary can check the
   plan against intent.
3. Dispatch the plan-adversary subagent (`subagent_type:
   "gated-pipeline:plan-adversary"`) with: the plan (path or inline
   text), the issue reference, and — if present — the proposed phase
   decomposition. The subagent is read-only and reads the profile itself.
4. Relay the subagent's findings verbatim-in-substance: severity-tagged
   (`blocker` / `concern` / `nit`), blockers first, each with what breaks +
   evidence + suggested fix, ending with the `BLOCKERS PRESENT` /
   `NO BLOCKERS` verdict.
5. Do NOT edit the plan or any code. This command only reports. Folding findings
   back into a plan is the human's call (or the orchestrator's, when run inside
   `/plan-issue`).
