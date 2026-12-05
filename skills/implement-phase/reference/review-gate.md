# §4 Local gate sequence — five gates, all before the first push

Every task in the phase is committed locally and the suite is green. Now review the
assembled phase as ONE unit: cross-task interactions are invisible to a per-task
review, and the author (`task-implementer`) must never be its own reviewer.

Run the gates in order. Each is a hard gate: fix blockers as their OWN commits under
§3 discipline, re-run the verification command, and re-gate. **Do NOT push with an
open blocker.**

---

## Gate 1 — Assemble the diff and MEASURE it

Assemble the unpushed phase diff vs the PR base:
- Integration model: `git diff origin/feature/<slug>...HEAD`
  (use the REMOTE ref — the local one goes stale after each squash-merge)
- Single-phase & legacy: `git diff <default-branch>...HEAD` (default branch from the
  profile's **Branching**)

This diff is the review unit. Now **count it** — a line target that is stated as a rule
but never measured is not a gate:

```
git diff --shortstat <base>...HEAD
```

Excluding lockfiles, generated files, and snapshot fixtures, if net reviewable lines
exceed the profile's **Branching → Phase size hard limit** (default 400; the target is
**Branching → Phase size target**, default 300), STOP and flag the phase for re-splitting before reviewing further. A
phase that blew its budget is a planning defect; pushing it anyway defeats the whole
small-PR design.

---

## Gate 2 — Independent review + plan conformance

Invoke the built-in **`/code-review`** skill on the assembled diff — if CI runs a
review too, use the SAME reviewer so local and CI findings stay consistent. Scale effort to the phase: a small mechanical
phase gets a quick pass; a dense one gets a deeper read.

**Give the reviewer the intent, not just the diff.** Pass this phase's task list and
the relevant `plan.md` section alongside it, plus the rules file from the profile's
**Project rules**, and require three verdicts:

1. **Is the code correct?** (the usual review)
2. **Is this what the phase said it would do?** Flag both directions:
   - **Shortfall** — a task marked `[x]` whose diff only partially implements its
     stated intent. A clean code review says nothing about this, and it is how
     "phase complete" ends up not being complete.
   - **Creep** — work present in the diff that no task asked for. (Cross-feature
     creep is Gate 5's / §5's scope-drift check; this is in-feature creep.)
3. **Does any spec in this diff duplicate an assertion another layer owns?**
   Required yes/no. If yes, name the owning spec (file:line) for each; the fix is to
   keep only what the touching layer uniquely observes and cite the owner (and the
   project's testing doc, if the profile's **Project rules** names one). Check the
   vacuous-assertion corollary in the same pass: a negative assertion with no positive
   counterpart in the file, an "every element matches" assertion over a collection
   whose size was never checked (empty passes), or a lone "does not raise" is a "yes"
   too.

Triage the findings:
- **Correctness bugs / would-break / project-rule violations (profile **Project
  rules**) / conformance shortfalls / owning-layer duplicates:** treat exactly like a
  RED gate. Fix each as its own commit (dispatch `task-implementer` —
  `subagent_type: "gated-pipeline:task-implementer"` — for non-trivial fixes; edit directly for
  trivial ones), re-run verification, re-review the changed area. Loop until clean.
- **Clear, quick cleanups (reuse/simplify):** apply if obviously correct and cheap;
  otherwise note for the human rather than gold-plating.
- **Low-confidence / stylistic nits:** record in the §7 summary for the human to
  decide; do not churn the diff over them.

---

## Gate 3 — Test integrity

Green is only meaningful if the tests still assert something. Run:

```
${CLAUDE_PLUGIN_ROOT}/skills/implement-phase/scripts/check-test-integrity.sh <base-ref>
```

It flags, in the phase diff: deleted spec files, removed examples, examples newly
`skip`/`xit`/`pending`/`xdescribe`/`xcontext`-ed, removed assertions, and newly added
lint-disable directives (`eslint-disable`, `# noqa`, `rubocop:disable`, and the like).

**Any hit is a blocker requiring explicit human sign-off** — never self-approve one.
Adding a lint disable in particular is a documented "ask first" rule, not a judgement
call the runner makes on its own.

**What this gate deliberately does NOT flag:** a test file changing alongside the
implementation it covers. That is normal and often mandatory — see §3.5 coupled
groups, where impl and its specs must change in lockstep to stay green. The blade is
narrow on purpose: it targets *weakening*, not *changing*.

Related failure worth watching for by eye: a spec that exists but asserts nothing
load-bearing. A self-declared "non-load-bearing" spec satisfies a task row while
covering nothing — if you write one, say so in the §7 UAT section as 🟡 manual, not
✅ verified.

---

## Gate 4 — Shared-surface spec expansion

Targeted per-task specs miss regressions in surfaces the phase merely *touched*.
Typical damage: hiding a form breaks a handful of end-to-end specs for other pages; a
duplicated form field breaks an unrelated upload spec — both caught only by CI, after
the push.

From the phase diff, identify every **shared surface** touched. Start from the
profile's **Shared surfaces** list — any changed path matching an entry there is a
shared surface. Then add, by judgement, anything else the diff touches that more than
one feature renders through or calls:
- a shared view, layout, or partial rendered by more than one page
- a shared client-side controller or script reused by more than one component
- a shared UI primitive
- a model / service / operation with more than one caller

For each, run that surface's **full** spec set locally before the push — not just the
specs for the task that touched it. If the phase touched no shared surface, note that
and continue.

---

## Gate 5 — Integrated smoke drive

**Isolated component-preview green ≠ integrated green.** A component can pass its preview gate
and still be invisible, mispositioned, or hiding a sibling once mounted in the real
view. Documented escapes: a selector that rendered invisible, and a card that hid the
form beneath it — both passed every per-phase gate.

**Read `smoke-gate.md`** and run its "Phase-level integrated smoke" section: boot the
app at `BASE_URL`, drive the phase's user-reachable path, and assert BOTH that the new
affordance renders AND that the pre-existing view still works.

A smoke failure is a blocker exactly like a RED verification. If the profile's
**Commands → Boot** is `none`, there is no stack to drive: record "no dev stack —
smoke skipped" and continue. If the phase has no
user-reachable surface (pure model/operation/migration work), record "no reachable
surface — smoke N/A" and continue.

---

Only when all five gates are clean do you proceed to §5 (scope-drift check, push, PR).
