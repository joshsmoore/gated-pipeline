# §7 Closing summary — three sections, in order

Output ALL THREE. This is the human's entire view of the phase.

---

## 1. Phase result

- Phase name, tasks completed (with IDs), number of commits, the PR URL, and a
  one-line "ready for your review" note.
- **CI status, stated explicitly** — ✅ confirmed green, or 🟡 known-red with the check
  name and why it's expected (per §6). Never leave CI status to be inferred from the PR.
- **Gate results** — one line each for the §4 gates: diff size (actual net lines vs the
  profile's **Branching → Phase size target**, default 300), review verdict, test-integrity result, shared surfaces re-tested,
  smoke result (with the URL of the issue comment carrying the screenshot).
- **Telemetry assertion** — whether `--assert` passed. If it FAILED, say so plainly and
  state that the retrospective will be blind to this phase. Do not report success over
  a silent no-op.
- **Permission denials** — if any tool call was auto-denied during the phase, list it.
  A denied call is not a completed one, and denials are the raw material for allowlist
  tuning at `/wrap-up` (`/gated-pipeline:wrap-up`).
- **Review nits deferred to you** — the low-confidence/stylistic findings from Gate 2.
- **Deviations** — any `→ Deviation:` lines recorded during the loop (§3 step 6).
- **Out-of-scope work discovered** — a follow-up, or a bug outside this phase.
  Recommend filing it via **`/create-issue`** (`/gated-pipeline:create-issue`)
  rather than scope-creeping the phase.
  If a foreign change was kept by explicit maintainer decision at §5's scope-drift
  check, record that decision here and note it must be flagged again in the PR body.

---

## 2. UAT (how to accept this phase)

Derive the user-facing acceptance checks for THIS phase from the `acceptance.feature`
scenarios its tasks serve (one row per `@AC-<n>`, titled with the id), else from
`spec.md` (Success Criteria / acceptance scenarios) and `quickstart.md` when present,
else from `plan.md` and the phase's own tasks. **Every acceptance criterion gets a row** — a criterion with
no task and no row is exactly where bugs hide.

List each as a concrete, human-runnable check (what to do → what to observe), tagged:

- ✅ **verified** — covered by an automated test; name the spec. For an `@AC-<n>`
  row that means its full-stack spec, carrying its reference (`<NNN>/AC-<n>`), ran green in this phase. Only use this tag if
  the spec actually asserts the behavior. A spec that exists but asserts nothing
  load-bearing is 🟡, not ✅.
- 🟡 **manual** — needs a human in the running app/browser; give the exact steps.
  Anything the §4 smoke drove counts as partially covered — say what the smoke asserted
  and what it did not.
- ⏳ **deferred** — this criterion is completed by a later phase; name the phase.

ALWAYS surface here any known-but-expected red (a downstream path a later phase
restores, an optional smoke that fails by design) so that "phase complete" is never
mistaken for "the feature works end to end."

---

## 3. Feature status

A table of EVERY phase in `tasks.md` (not just this one), rendered as a box-drawing
table:

```
┌───────┬─────────────────────────────────────────────────┬─────────────────────────────────────────┐
│ Phase │                      Story                      │                 Status                  │
├───────┼─────────────────────────────────────────────────┼─────────────────────────────────────────┤
│ 1–3   │ Setup / Foundational / US1                      │ ✅ done                                 │
├───────┼─────────────────────────────────────────────────┼─────────────────────────────────────────┤
│ 4     │ US2 — saved items keep their order              │ ✅ just done                            │
├───────┼─────────────────────────────────────────────────┼─────────────────────────────────────────┤
│ 5     │ US3 — remove the interim flag (T013–T014)       │ next                                    │
├───────┼─────────────────────────────────────────────────┼─────────────────────────────────────────┤
│ 6     │ US4 — live preview parity (T015)                │ pending — fixes the preview break above │
├───────┼─────────────────────────────────────────────────┼─────────────────────────────────────────┤
│ 7     │ Polish — grep-zero, lint, full gate (T016–T018) │ pending                                 │
└───────┴─────────────────────────────────────────────────┴─────────────────────────────────────────┘
```
**Derive each row's status from PHASE-PR MERGE STATE first, checkboxes second.** In the
integration model each phase branch carries independent checkbox state, so an
on-branch `tasks.md` can show a merged phase as unchecked. A phase whose PR is merged
into the integration branch is `✅ done` (the phase that just finished is
`✅ just done`); the first unmerged phase is `next`; the rest are `pending`. Fall back
to checkbox state only in the single-phase and legacy models. If merge state and
checkboxes disagree, show merge state and note the discrepancy.

Collapse contiguous already-done phases into one row (e.g. `1–3`) when it keeps the
table readable. Append a short `pending — …` note when a later phase is required to
resolve a known-expected red surfaced in the UAT section.

---

Then end the turn. Do NOT start the next phase.
