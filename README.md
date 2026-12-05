# gated-pipeline

An issue → plan → build → QA → ship pipeline for [Claude Code](https://code.claude.com),
packaged as a plugin. Every stage has an **independent gate that halts for a human**.
Nothing moves on to the next stage by itself, and your default branch only ever receives a
feature that has been planned, attacked, reviewed and acceptance-tested.

It was extracted from the pipeline that builds a production Rails app, and made
stack-neutral: everything specific to your project lives in one profile file.

## The flow

```
/create-issue <idea>            (optional: when there's no issue yet)
  draft a planning-ready issue → set its type → add to your Project → HALT → create

/plan-issue <issue#>
  fetch issue → route the lane → write the run-log → plan
  → plan-adversary attacks it → APPROVAL GATE ✋ → cut the feature branch → STOP

/build-feature                   (default lane: one branch, one PR)
  skeleton commit → STOP A ✋ architecture review
  → build until the quality gate is green
  → code review · test integrity · shared-surface specs · smoke
  → PR, CI green → STOP B ✋ architecture review with metrics

/implement-phase [phase]         (phased lanes, once per phase)
  one local commit per task (fresh-context implementer)
  → five-gate pre-push sequence → one push → small draft PR into the feature branch
  → CI green → ready ✋ → you review and merge

/qa-feature
  boot the app → drive the acceptance criteria in a browser → evidence on the issue
  → flag scenarios with no automated spec → QA-REPORT.md → READY / BLOCKERS ✋

/wrap-up
  open the feature → default-branch PR (the one deploy) → pipeline retrospective
  → durable run-record ✋ → you merge → /wrap-up --teardown
```

`/quick <desc>` is the escape lane for trivial changes (typo, copy, one-line fix). It opens
one small PR and has a tripwire that sends anything non-trivial back to `/plan-issue`.
`/status` prints where a feature is and what to run next. `/review-plan` runs the
adversary on any plan, on its own.

Plugin commands are namespaced, so `/plan-issue` is invoked as
`/gated-pipeline:plan-issue`.

## Why it's shaped this way

- **The author is never the reviewer.** `task-implementer` writes code in a fresh context;
  a separate review pass, the test-integrity check and `qa-runner` judge it.
- **The bug that costs most passes every local test.** A plan that touches storage, auth,
  env vars, migrations or anything production does differently from your laptop is where
  "green locally, broken in prod" comes from. The `plan-adversary` hunts exactly that,
  against the list of contracts in your profile, before any code exists.
- **Lane and chunk size are separate choices.** The lane (skeleton, light, heavy) sets the
  planning ceremony. On the phased lanes, work is split into ~300-line phases whatever the
  lane, because review size is what keeps review honest.
- **Review size is decoupled from deploy size.** Phase PRs target a feature integration
  branch. The default branch sees one PR per feature, after QA.
- **Gates state their outcome as data.** Each gate writes JSON through `claude-state`;
  `claude-status` reads it instead of re-parsing prose (which got numbers wrong often
  enough to need this).

## Install

```bash
claude plugin marketplace add joshsmoore/gated-pipeline
```

```bash
claude plugin install gated-pipeline@gated-pipeline
```

Then, in each project that uses it:

1. Copy [`templates/pipeline.md`](templates/pipeline.md) to `.claude/pipeline.md` and fill
   it in. [`examples/rails-hotwire-app/pipeline.md`](examples/rails-hotwire-app/pipeline.md)
   is a complete real-world profile.
2. Merge [`templates/settings.json`](templates/settings.json)'s deny list into your
   `.claude/settings.json` (recommended, see **Safety**).
3. Restart Claude Code so the hooks load.

The hooks do nothing in projects without `.claude/pipeline.md`.

### Requirements

- `git` and the [`gh` CLI](https://cli.github.com), authenticated. The pipeline is
  GitHub-centric: issues, PRs, CI status.
- Ruby on the host for `claude-status` / `claude-state` (standard library only; the specs run on 3.3).
- `jq` for the activity-log hook (it no-ops without it).
- A browser tool Claude can drive (Playwright MCP or similar) for `/qa-feature` and the
  smoke gate.
- Optional: [GitHub Spec Kit](https://github.com/github/spec-kit) for the HEAVY planning
  lane. Without it, the heavy-lane artifacts are written by hand using the same headings.

## The profile

`.claude/pipeline.md` is the only place your stack appears. Sections:

| Section | Used by |
|---|---|
| Project rules | adversary and reviewer treat each hard rule as a blocker |
| Commands | boot, base URL, test, lint, quality gate, stop — every gate that runs something |
| Prod contracts | lane routing, the `/quick` tripwire, the adversary's main hunt |
| Architecture review | Stop A / Stop B in `/build-feature` |
| Shared surfaces | the review gate re-runs other features' specs when these change |
| Specs | QA's coverage check, known flakes |
| Critical flows | journeys QA re-drives whenever a feature touches them |
| UI | the per-task visual gate (optional) |
| Issue tracker | issue types and Project for `/create-issue` |
| Branching | default branch, worktree dir, phase size |
| Evidence | where screenshots go before they're attached to the issue |

Leave an entry as `none` to turn off what depends on it; each one says what that is.

## Artifacts

Everything for a feature lives under `specs/<NNN>-<slug>/`:

| File | Written by | Purpose |
|---|---|---|
| `orchestration-log.md` | `/plan-issue` | append-only audit trail: lane choice and evidence, decomposition, adversary findings and their dispositions, approvals. Edit the lane line and re-run to override. |
| `plan.md`, `tasks.md` | `/plan-issue` | the plan and the phased task list |
| `spec.md`, `data-model.md`, `contracts/`… | `/plan-issue` (heavy lane) | Spec Kit artifacts |
| `QA-REPORT.md` | `/qa-feature` | per-criterion PASS/FAIL, evidence, coverage gaps, verdict |
| `status/` | hooks + `claude-status` | live dashboard (`status.html`), state JSON, activity log. Gitignore it. |
| `run-record.json`, `RETROSPECTIVE.md` | `/wrap-up` | the durable record of the run and a review of the process itself |

Screenshots are attached to the feature's GitHub issue, never committed
([`reference/issue-attachments.md`](reference/issue-attachments.md)).

Add this to your `.gitignore`:

```
specs/*/status/
.claude/logs/
tmp/qa-evidence/
```

## Branches

- `feature/<NNN>-<slug>`: the integration branch, cut by `/plan-issue`. Only its final PR
  deploys.
- `phase/<NNN>-<slug>-p<N>`: one per phase on the phased lanes; its PR targets the feature
  branch.

## Safety

The wall that matters is **branch protection on your default branch**: no direct pushes,
no force-pushes, PRs with green CI required, and `enforce_admins` on so it binds the token
Claude uses. It's the one layer no local command can get around.

The deny list in `templates/settings.json` is defense in depth: it stops force-pushes,
history rewrites, merges and secret reads early. Pattern rules are best-effort (a command
can always be built indirectly), so don't treat them as the wall. The pipeline never merges
a PR: merging is always the human's call.

## Subagents

| Agent | Role |
|---|---|
| `plan-adversary` | attacks a plan for prod-contract bugs and hard-rule violations (read-only) |
| `task-implementer` | implements exactly one task in a fresh context and self-verifies |
| `qa-runner` | boots and drives the app against the acceptance criteria (report-only) |
| `pipeline-retrospective` | reviews a finished run's records for gate leaks, friction and waste |

## Development

```bash
rspec spec
```

The specs cover the status tools' parsers and writers and need only Ruby and the
`rspec` gem.

## License

MIT
