---
description: Feature-level acceptance gate. Once all phases are merged into the feature branch, drives the running app (browser tools) against the feature's acceptance criteria, flags acceptance scenarios with no spec coverage, attaches the screenshots to the feature's issue (never committed), and writes QA-REPORT.md with a READY/BLOCKERS verdict. Run BEFORE opening the feature→default-branch PR. Report-only — never edits code or opens PRs.
---

# /qa-feature

`/qa-feature` (`/gated-pipeline:qa-feature`) is the end-to-end acceptance
gate that sits between "all phases merged into the feature branch" and "open the
feature→default-branch PR (the one deploy)." It verifies the **assembled feature
actually does what the issue asked** — the cross-phase user journey and the 🟡
*manual* UAT items that per-phase unit/component gates and CI can't cover.

It is **complementary** to the other gates (per-phase `/code-review`, the per-task
visual gate from the profile's **UI** section, the CI spec suite); it does not
duplicate them. It is **report-only**: it never edits code, writes specs, or
opens/merges PRs. Its one outward write is the evidence comment on the feature's
issue.

Read `.claude/pipeline.md` (the pipeline profile). If it's missing, stop and tell
the user to copy the plugin's `templates/pipeline.md` there. The default branch is
the profile's **Branching → Default branch**.

`$ARGUMENTS` (optional): a feature slug or dir. If empty, resolve from the current
branch.

## Tooling
- **File reads + report:** the native Read/Write/Edit tools.
- **App control:** any available browser / Playwright MCP tools (via the
  `qa-runner` subagent).
- **Branch/diff checks:** Bash (read-only git) + `gh` (a GitHub MCP works too).

## 1. Preconditions (STOP if unmet)
- **Resolve the feature** dir (`specs/<NNN>-<slug>/`) and confirm the current branch
  is the **feature integration branch** (`feature/<NNN>-<slug>`). If on a phase
  branch or the default branch, STOP and tell the human to check out the feature
  branch.
- **Confirm the feature is fully assembled — via GIT MERGE STATE, not checkboxes.**
  `tasks.md` checkboxes are marked LOCALLY during each phase's per-task loop (before
  that phase's PR is merged), so all-`[x]` does NOT prove every phase landed on the
  feature branch. Verify the real state instead:
  - **No open phase PR targets the feature branch** — `gh pr list --base
    feature/<NNN>-<slug> --state open` (or the GitHub MCP equivalent) returns none.
  - **Every `phase/<NNN>-<slug>-p*` branch is merged in** — `git branch --merged
    feature/<NNN>-<slug>` includes them (or their commits appear in `git log`).
  If any phase PR is still open or any phase branch is unmerged, STOP and report
  which — QA runs only on a fully-merged feature. (Use `tasks.md` all-`[x]` only as a
  secondary sanity check, never as the gate.)
- On a SKELETON feature there are no phase PRs or branches, so this check passes;
  the single PR to the default branch being open is expected.
- Confirm the feature branch is up to date with its remote and the working tree is
  clean (Bash, read-only). If not, STOP and report.

## 2. Dispatch the QA subagent
- Dispatch the **`qa-runner`** subagent (`subagent_type:
  "gated-pipeline:qa-runner"`) with: the feature dir, the originating issue
  ref, the default branch name (for the diff), and the evidence dir
  `<evidence-dir>/<NNN>-<slug>/`, where `<evidence-dir>` is the profile's
  **Evidence → Local screenshot directory** (gitignored — screenshots are never
  committed; see `${CLAUDE_PLUGIN_ROOT}/reference/issue-attachments.md`).
- The subagent loads the scenarios from `acceptance.feature`, runs each one's
  full-stack spec (the profile's **Specs → Run acceptance specs**), boots the app
  (the profile's **Commands → Boot the dev stack**), drives each scenario live
  (capturing screenshots), re-drives any touched **Critical flows**, attaches the
  screenshots to the issue in one comment, writes
  `specs/<NNN>-<slug>/QA-REPORT.md`, and returns a verdict. A scenario without a
  passing full-stack spec blocks.
  It does the driving in a fresh context so this command stays clean.
- If the profile's **Boot** is `none` and no app answers at the base URL, the
  subagent returns `BLOCKED`; say so and offer Human-click mode below.

### Human-click mode
Use this when the browser can't complete the journey itself: for example, an auth
provider's 2FA on the headless browser, or a state only the human can produce.
Don't declare QA blocked and don't skip the scenario.

1. Write numbered steps from the acceptance criteria, using data that will actually
   show the behaviour (check the dev DB first; existing rows can hide it).
2. Give the human one small batch at a time, and say what they should see.
3. Check the server side yourself for each step: logs, DB rows, jobs, push/socket
   messages.
4. For a failure state, trigger the failure for real. A one-off script that
   triggers a broadcast or push may need to wait a few seconds before exiting, or
   the message is lost with the process.
5. Write `QA-REPORT.md` as usual, marking each scenario `human-clicked` and recording
   what you checked on the server. Screenshots the human shares count as evidence;
   if none are attached, say `NOT ATTACHED`.

Run this in the orchestrating session, not through `qa-runner`.

## 3. State the verdict as fact
Before relaying anything, record the verdict where the tooling reads it:
```bash
claude-state --slug <NNN>-<slug> --gate qa --assert \
  --json '{"verdict":"<READY|BLOCKERS>","scenarios":{"total":<n>,"passed":<n>},
           "acceptance":{"specs_found":<n>,"specs_passing":<n>},
           "blockers":<n>,"coverage_gaps":<n>}'
```
`claude-status` has misreported `qa.present: false` against a READY
`QA-REPORT.md` when it had to infer the verdict from prose. Stating it here means
it no longer has to.

## 4. Surface the result (report-only — no fixes, no final PR)
Relay to the human:
- The **verdict**: `READY` or `BLOCKERS`.
- A per-scenario roll-up: id, spec result, live result. Then the count of
  scenarios with no passing spec and of coverage gaps.
- The `QA-REPORT.md` path and the **evidence comment URL** on the issue. If the
  subagent stopped because GitHub is signed out in the browser, ask the human to
  sign in there and re-dispatch; if it reported `NOT ATTACHED`, say so.
- **Out-of-scope findings** — any real bug or coverage gap outside THIS feature's
  scope: recommend filing each via **`/create-issue`**
  (`/gated-pipeline:create-issue`) (this command is report-only, so suggest
  it for the human to run — do not create issues yourself).

Then:
- **READY:** tell the human the feature passed acceptance and to run `/wrap-up`
  (`/gated-pipeline:wrap-up`). On SKELETON the PR is already open; do not
  merge it — that is the human's action. On a phased lane, the single
  `feature/<NNN>-<slug>` → default-branch PR (the one deploy) comes next.
- **BLOCKERS:** do NOT fix anything here. On SKELETON, the failures go to
  **`/build-feature fix`** on the same branch. On a phased lane, they go back through
  the normal loop as a **fix phase** (add/adjust tasks in `tasks.md`, run
  `/implement-phase` for a small fix PR into the feature branch). Then re-run
  `/qa-feature`. Surface
  the blocking scenarios so the human can decide.

This command NEVER edits application code, writes specs, or opens/merges PRs.
