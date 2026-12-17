# <NNN> <Title>: plan

Issue: #<n>. One branch, one PR. Review happens twice, with the tools named in the
pipeline profile's **Architecture review** (or the diff and this plan's layer list
when those are `none`): on the skeleton commit (architecture) and on the PR
(metrics). The profile's **Commands → Quality gate** (or the full suite + lint when
it is `none`) must be green before every push.

Stop A: review | skip (skip only if this adds no new classes)
Estimated size: <n> lines
Plan revision: <N> (the review page: `plan-review/index.html`, published as the
feature's plan artifact)

Use cases: `acceptance.feature` (the acceptance contract). Diagrams, code design and
the acceptance coverage table: `design.md`. Open questions: `questions.md`.

## Verified facts this plan rests on
Each is re-derived from the code, with the class or method named. Nothing from memory.

## Architecture (the skeleton commit)
Inner layers first, matching the profile's **Architecture review → Layering policy**.

| Layer | Class | Job |
|---|---|---|
| models | `Thing` (changed) | |
| services | `Things::Create` | |

Dependency rule check: which layer calls which, and that nothing inner names an
outer class.

## Where the logic lives (so the quality gate sees it)
Which decisions go in which measured layer. Name anything that can't: visual,
template and front-end JS behaviour, and what gates it instead (the profile's
**UI** visual gate, front-end unit tests, system spec, QA).

## Failure paths and ordering
What the user sees when each job, broadcast or external call fails. What can arrive
out of order or concurrently. The review checks the build against this section.

## Design points to settle in the skeleton review
The open choices, each with a proposal and its alternative.

## Spike (only if something is unknown)
The question, the timebox, and the result once run.

## Order of work (commits)
0. Skeleton: every class above with real names, signatures and empty bodies;
   migrations written. Stop for the architecture review.
1. <layer> with specs. Serves: AC-<n>.
N. The full-stack specs for AC-<n>, AC-<m>, in the commit that makes them pass, or
   the last commit at the latest. Every scenario in `acceptance.feature` is
   named by exactly one commit here.

## Gates
- Quality gate green (for example: lint, specs, changed-line coverage, zero
  surviving mutants on changed lines — whatever the profile's command enforces).
- Duplication pairs touching new code (if the gate reports them): one line each in
  the PR body, extract or keep.
- Local gates: code review, test integrity, shared-surface specs, smoke.
- Acceptance suite green: every `@AC-<n>` has a full-stack spec carrying its reference (`<NNN>/AC-<n>`),
  and each new one fails with the feature's code reverted.

## Prod steps
Each with how to confirm it worked, and any record it assumes exists. Check each
entry in the profile's **Prod contracts** this feature touches.

## Out of scope
Each item filed through `/create-issue`.
