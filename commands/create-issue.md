---
description: Turn a rough idea into a well-formed GitHub issue for this repo — drafts a structured issue (problem / acceptance / scope / planning-signals), classifies it with the issue Type (or label) the pipeline profile names, and adds it to the team Project if one is configured. Halts for your review before creating. Shaped so /plan-issue can route and decompose it accurately.
---

# /create-issue

Expand a rough idea into a complete, planning-ready GitHub issue
(`/create-issue`, `/gated-pipeline:create-issue`). It drafts the issue,
**HALTS for your review**, then on approval creates it with the right **Type** and
adds it to the team Project. The body is deliberately structured so `/plan-issue`
can route the lane and plan straight from the issue text.

Read `.claude/pipeline.md` (the pipeline profile). If it's missing, stop and tell
the user to copy the plugin's `templates/pipeline.md` there. This command uses its
**Issue tracker** section (Issue types, GitHub Project) and its **Prod contracts**.

`$ARGUMENTS`: the rough idea (a sentence or a paragraph); optionally a type hint.

## Tooling — `gh` by default
- **Issue create / read / search:** `gh issue create`, `gh issue view`,
  `gh search issues --repo <owner/repo>` (a GitHub MCP, if you have one, is a fine
  alternative for these).
- **Native issue Type + Projects v2:** use `gh` for these:
  `gh issue edit <n> --type "<Type>"` and `gh project item-add`. (If `--type` is
  unavailable on the installed `gh`, set the type via the GraphQL `updateIssue`
  mutation with the chosen Type's `issueTypeId` — get the id from
  `gh api /orgs/<owner>/issue-types`, where `<owner>` comes from
  `gh repo view --json owner --jq .owner.login`; never hard-code it. Do NOT use
  `addSubIssue`: that links parent/child issues and is unrelated to issue Types.
  Never encode a native type as a label.)
- No repo-file writes. (If you ever must write a file, use the native Write/Edit
  tools.)
- Any content search: `grep -r` / `rg` or `gh search issues`, never
  `find … -exec`.

## Story type — follows the profile's Issue tracker → Issue types
The entry takes one of three forms:
- **A list of native Types** (e.g. `Bug, Feature, Task`) — pick EXACTLY one from
  that list and set it with the native Type field, NEVER a label. Rough rubric to
  map an idea onto whatever names the list uses: something broken → the bug-like
  type; new user-facing functionality → the feature-like type; refactor,
  tech-debt, tests, devex with no new user-facing behavior → the
  improvement/task-like type.
- **`labels`** — the project classifies with labels instead. Pick one type label
  from the repo's existing labels (`gh label list`) using the same rubric, and
  apply it with `gh issue create --label`. Do not invent new labels.
- **`none`** — skip classification entirely; draft and create without a Type or
  label.

If it's genuinely ambiguous between two types, ASK the human. When native Types are
in use, do **not** also encode the type as a label — that is exactly the drift
native Types replace. Omit other labels entirely unless the human asks for a
specific non-type label (priority/area).

## 1. Understand + expand the idea
- Restate the idea; name the user/problem and the desired outcome.
- **Dedupe:** search existing issues (`gh search issues --repo <owner/repo>`) for a
  close match; if one exists, surface it and ask before creating a new one.
- Infer the **Type** via the rubric above (unless Issue types is `none`).
- Surface the **planning signals** `/plan-issue` will score on, so the issue states
  them explicitly rather than leaving the router to guess:
  - **Prod / external contract** touched? — check every entry in the profile's
    **Prod contracts**, plus the universal ones: new ENV or deploy config, a
    migration / schema change, storage that differs between local and prod, or a
    new external service / auth integration. List which, or "none".
  - **Ambiguity** — unresolved design decisions, or a locked decision? State it.

## 2. Draft the issue — HALT for review (do NOT create yet)
Compose and present in chat:
- **Title** — imperative, specific, < ~70 chars.
- **Type** — one from the profile's list, or the type label (with a one-line why);
  omit when Issue types is `none`.
- **Body** — this exact structure:

  ```
  ## Problem / context
  <what + why — the user-facing or maintenance pain this addresses>

  ## Acceptance criteria
  - [ ] <concrete, testable outcome>
  - [ ] …

  ## Scope
  - <what's in>

  ## Out of scope
  - <what's explicitly deferred>

  ## Notes for planning
  - **Prod/external contract:** <which surfaces, or "none">
  - **Design questions / ambiguity:** <open questions, or "decision locked: …">
  ```

Then STOP and end the turn with: *"Create this issue, or tell me what to change."*
Do NOT create the issue until the human approves. If the human edits, revise and
re-present.

## 3. On approval — create + classify + add to the Project
- Create the issue via `gh issue create --title … --body-file …` (add
  `--label "<type label>"` in `labels` mode).
- In native-Types mode, set the Type: `gh issue edit <number> --type "<Type>"`.
  In `none` mode, skip this.
- If the profile's **Issue tracker → GitHub Project** is set (e.g.
  `4 --owner my-org`), add the issue to it:
  `gh project item-add <that value> --url <issue-url>`. Leave the Project Status at
  its default. If it is `none`, skip this step.
- Report: the issue number + URL, the Type or label set (if any), and confirmation
  it's on the Project (if one is configured).
- Suggest the next step: **`/plan-issue <number>`** to plan it (or **`/quick`** if
  it turns out trivial).
