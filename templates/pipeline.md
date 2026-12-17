# Pipeline profile

<!--
Copy this file to `.claude/pipeline.md` in your project and fill it in.
Every command, skill and agent in gated-pipeline reads it before acting.
Keep the headings exactly as written: the pipeline looks sections up by heading.
A section you delete or leave as "none" turns off whatever depends on it; each
section says what that is.
-->

## Project rules

<!-- Where your project's non-negotiable rules live. The plan-adversary treats a
violation of any of them as a blocker, and the code reviewer checks the diff
against them. -->

- Rules file: `CLAUDE.md`
- Supporting docs the planner should read before non-trivial work: none

## Commands

<!-- Shell commands the pipeline runs. Each must work from the repo root (and from
a git worktree root). Use "none" for any you don't have. -->

- Boot the dev stack: `none`
  <!-- Must be safe to re-run and should print or expose the app's URL. -->
- Resolve the app's base URL: `echo http://localhost:3000`
  <!-- Must print one URL. If parallel worktrees each run their own stack, make this
  look up the worktree's own port; never hard-code one shared port. -->
- Run a command inside the stack: `none`
  <!-- A prefix such as `docker compose exec -T web`. "none" = run on the host. -->
- Fast verification (targeted tests): `none`
  <!-- Run after every task. `{files}` is replaced with the spec/test files touched. -->
- Full test suite: `none`
- Lint changed files: `none`
- Quality gate: `none`
  <!-- Optional: one command that must be green before a PR opens (coverage,
  mutation, complexity...). "none" = the full suite + lint stand in for it. -->
- Stop the dev stack: `none`
  <!-- Used by `/wrap-up --teardown`. -->

## Prod contracts

<!-- The things local tests don't exercise but production does. A plan that touches
one without addressing it is the bug class this pipeline exists to catch. The lane
router routes any issue touching one to the HEAVY lane, `/quick` refuses to touch
one, and the plan-adversary interrogates every plan against each entry.

One bullet per contract: what it is, how to spot that a change touches it, and what
a plan must say about it. Examples of the shape: -->

- **New environment variable** — any new `ENV[...]` / config key. The plan must
  name where it is set in production and give a safe local default.
- **Database migration** — must be additive and reversible, or carry an explicit
  data/rollback plan. Flag deploy-ordering hazards (code that needs a column the
  same deploy creates).
- **Long-running work in a request** — anything slow belongs in a background job.

## Architecture review

<!-- Optional. The default /build-feature lane stops twice for a human
architecture review: once on a skeleton commit, once on the finished PR. Name the
tools that make that review easy. "none" = the human reviews the diff and the plan's
layer list instead. -->

- Skeleton review command: `none`
- PR review command: `none`  <!-- `{pr}` is replaced with the PR number. -->
- Layering policy: none
  <!-- A file or a short list, inner layers first. The adversary flags any plan in
  which an inner layer names an outer one. -->

## Shared surfaces

<!-- Paths that many features render through. When a phase changes one, the review
gate re-runs the specs of every feature that uses it, not only this feature's. -->

- none

## Specs

<!-- Where acceptance coverage lives. Every use case in a feature's
acceptance.feature gets a full-stack spec: a browser spec (Playwright, or your
framework's system specs) in the end-to-end directory, or a request/integration
spec for a scenario tagged @non-ui. Each spec carries its scenario reference, the
feature number and the id (`042/AC-3`), in its title or a tag, so the pipeline
finds it with `plan-review --find-specs`. QA blocks on a scenario
with no such spec. -->

- End-to-end / system specs: none
- Request / integration specs: none
- Run acceptance specs: `none`
  <!-- `{files}` is replaced with the spec files that carry the feature's scenario
  references. e.g. `npx playwright test {files}` or `bundle exec rspec {files}`. Prefix
  it with "Run a command inside the stack" yourself if it must run there.
  "none" = QA cannot run them and reports every scenario as unproved. -->
- Known flakes (not regressions, don't block on them): none

## Critical flows

<!-- User journeys QA must re-drive whenever a feature touches them, with the specs
that must exist for each. "none" = QA drives only the feature's own criteria. -->

- none

## UI

<!-- Optional. Turns on the per-task visual gate in /implement-phase. -->

- Component preview URL: none
  <!-- e.g. `{base_url}/lookbook/preview/{group}/{component}/{scenario}` -->
- UI rules the visual gate checks: none

## Issue tracker

<!-- Used by /create-issue and the lane router. -->

- Issue types: Bug, Feature, Task
  <!-- Native GitHub issue Types (not labels), if your org uses them. Write
  "labels" to use labels instead, or "none" to skip typing. -->
- GitHub Project: none
  <!-- e.g. `4 --owner my-org`. New issues are added to it. -->

## Branching

- Default branch: `main`
- Worktree directory: `.claude/worktrees`
- Phase size target (net reviewable lines): 300
- Phase size hard limit: 400

## Evidence

<!-- QA and smoke screenshots are uploaded to the feature's GitHub issue, never
committed. -->

- Local screenshot directory (gitignored): `tmp/qa-evidence`
- Guard that blocks committed screenshots: none
