---
description: Trivial-change escape lane — for a genuinely small, low-risk change (typo, copy tweak, doc/config one-liner, tiny bugfix) make it directly on a short branch and open ONE PR, skipping the /plan-issue pipeline. Has a tripwire that STOPS and routes to /plan-issue if the change turns out not to be trivial.
---

# /quick

For changes too small to deserve the full pipeline (`/quick`,
`/gated-pipeline:quick`). Makes the change on a short branch off the default
branch, runs the touched verification, commits, pushes, and opens ONE small PR —
**no lane routing, no phase decomposition, no adversary, no QA gate.** The point is
to NOT route a 10-minute change through heavyweight ceremony (the thing that kills
adoption of process tooling).

Read `.claude/pipeline.md` (the pipeline profile). If it's missing, stop and tell
the user to copy the plugin's `templates/pipeline.md` there.

`$ARGUMENTS`: a short description of the change (and/or a GitHub issue number).

## Triviality tripwire (check FIRST — this is the entire safety of this lane)
Use `/quick` ONLY for a change that is ALL of:
- **Small:** ≤ ~2 files and ≤ ~50 net lines (a sweep across many files is NOT trivial).
- **No new behavior/flow:** a typo, copy/string tweak, doc or comment edit, a config
  one-liner, or a one-line bugfix — not a feature.
- **No prod/external contract touched:** nothing touching any entry in the
  profile's **Prod contracts**, and none of the universal ones — a new ENV or
  deploy setting, a migration / schema change, storage, auth, or a new external
  service / HTTP integration.
- **No new architecture:** no new layer-level class (model, component, service,
  job…), and nothing the profile's **Project rules** marks as a structural rule
  (data-model shape, authorization scoping, shared templates).

If the change FAILS any of these — **or you are unsure** — STOP and tell the human
to use **`/plan-issue`** instead. This lane has no plan gate, no adversarial review,
and no phasing, so it must never carry that risk. When in doubt, route to `/plan-issue`.

## Tooling
- File edits: the native Write/Edit tools, or Bash where that's shorter.
- Search: `grep -r` / `rg`, never `find … -exec`.
- PR: `gh pr create` (or a GitHub MCP if you have one). Local git for commit/push.

## Flow
1. **Run the tripwire check** above. Non-trivial or unsure → STOP, route to `/plan-issue`.
2. Cut a short branch off the up-to-date default branch (profile **Branching →
   Default branch**; never work on it directly):
   `git checkout <default> && git pull --ff-only && git checkout -b <prefix>/<slug>`
   — `fix/` for a bugfix, `docs/` / `chore/` otherwise.
3. Make the change.
4. **Verify:** run the verification scoped to what you touched — the profile's
   **Commands → Fast verification** on the touched tests plus **Commands → Lint
   changed files** (prefixed with **Run a command inside the stack** if set); the
   **Full test suite** if it's cheap. If a command is `none`, say which check you
   skipped. Do NOT commit on red.
5. **Commit** one focused commit (reference the issue if given); **push** the branch.
6. **Open ONE PR** to the default branch (`gh pr create`); leave it in
   for human review + CI. Do NOT merge — branch protection + the human gate own that.
7. Summarize: what changed, the PR URL, and CI status.

This lane never creates a feature integration branch, never decomposes into phases,
and never runs the adversary or QA gate. **If partway through the change grows past
the tripwire bounds, STOP and convert to `/plan-issue`** rather than pushing a big
change through the no-gate path.
