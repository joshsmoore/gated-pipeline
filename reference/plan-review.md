# The plan review page and its sources

`/plan-issue` writes three sources beside `plan.md` in `specs/<NNN>-<slug>/`, and
`${CLAUDE_PLUGIN_ROOT}/bin/plan-review` combines them into one page, published as
the feature's plan artifact. The human reviews the page. Implementation, QA,
`/wrap-up` and the adversary read the sources: that is why they stay files.

## `acceptance.feature`: the use cases (the acceptance contract)

Gherkin. One `Feature:`, then one scenario per use case. These scenarios are the
feature's acceptance criteria. Once approved they are copied into the issue body,
every scenario gets an automated full-stack spec, and QA's verdict is decided
against them.

```gherkin
Feature: Export a resume as PDF
  As a signed-in user I want a PDF of my resume so I can send it to employers.

  @AC-1 @P1
  Scenario: Export downloads a PDF
    Given I am signed in with a saved resume
    When I click "Export PDF"
    Then I see "Preparing your PDF…"
    And a PDF named "resume.pdf" downloads within 15 seconds

  @AC-2 @P1
  Scenario: The user sees a failed export
    Given the PDF renderer is unavailable
    When I click "Export PDF"
    Then I see "We couldn't build your PDF. Try again."

  @AC-3 @P2 @non-ui
  Scenario: The export job retries once
    Given the renderer fails once
    When the export job runs
    Then the PDF is built on the retry
```

Rules (`plan-review --lint` checks the first three):
- Every scenario has a unique `@AC-<n>` id and a priority tag: `@P1` (the core
  promise), `@P2` or `@P3`. Ids are never renumbered or reused once rendered: a
  dropped scenario leaves a gap, and a split one becomes `AC-4a`/`AC-4b`.
- Every scenario has a `Then`, and each `Then` names something an observer can
  check: text on screen, a URL, a downloaded file, a row, an email. "It works" is
  not a `Then`.
- `@non-ui` marks a scenario a browser cannot observe (a job, an API, a CLI, CI
  config). It is proved by a request or integration spec instead of a browser spec.
  Everything else is proved in a real browser.
- Every acceptance bullet in the issue body and its comments maps to at least one
  scenario. Cover the failure paths too: what the user sees when a job, a broadcast
  or an external call fails.
- Use data that shows the behaviour. Literal values (copy, counts, time budgets)
  are written in the step, not "the right message".
- A number taken from the issue is checked against the code before it is written
  into a step. An unchecked number in a scenario becomes a criterion nobody can meet.

## `design.md`: diagrams and code design

- **Flow diagrams in Mermaid** (fenced ```` ```mermaid ```` blocks, rendered on the
  page): at least the user flow (`flowchart`) through the new behaviour, including
  its failure branches. Add a `sequenceDiagram` when more than two components talk,
  for example request → job → broadcast, and a `stateDiagram-v2` or `erDiagram`
  when the feature adds states or tables.
- **Code design**: the layer / class / job table (the same one `plan.md` uses on the
  SKELETON lane), the public signatures of new and changed classes as code blocks,
  the files touched, and which `@AC-<n>` each piece serves.
- **Acceptance coverage**: one row per scenario: id, the spec file that will prove
  it (a browser spec, or a request/integration spec for `@non-ui`), and the commit
  or task that adds it.

## `questions.md`: open questions and suggestions

- **Open questions**: numbered. Each gives the proposed answer, the alternative and
  what changes if the human picks the alternative. Answered questions stay, marked
  `RESOLVED (rev <n>): <answer>`, so the diff shows when each was settled.
- **Suggestions**: things the human didn't ask for that the planner recommends,
  such as a smaller scope, a follow-up issue or a risk worth paying for now. Each is
  marked as in this plan or proposed for later.

## Revisions

Each round of review is one revision. To make one:

```bash
${CLAUDE_PLUGIN_ROOT}/bin/plan-review --slug <NNN>-<slug> --note "<what changed and why>"
```

It lints `acceptance.feature` (and refuses to render a failing one), snapshots
every source into `plan-review/rev-<N>/src/`, and rewrites `plan-review/index.html`.
That one page holds everything, in this order:

1. **Changes since rev N-1**: a unified diff of every source that changed (on
   revision 1, a note that there is nothing to compare yet).
2. **Use cases**: a table of the scenarios (id, priority, what proves it), then
   the Gherkin.
3. **Design**, with the Mermaid diagrams rendered; **Open questions**; **Plan**;
   **Tasks** and **Spec** when they exist.
4. **Revisions**: each revision's note, time and changed files, with its diff.

A round in which nothing changed is refused. `/plan-issue` publishes the page as
one claude.ai artifact per feature and republishes it each revision (the
artifact's link is kept in `plan-review/artifact.json`), so the human keeps one
link and the artifact's own version history matches the revisions. `plan-review/`
is committed with the rest of the feature dir, so the history stays with the
feature after merge.

The page loads `marked` and `mermaid` from jsdelivr, pinned to exact versions.
Offline, it shows the sources as plain text.

## Review comments

The human can review by commenting anywhere on the published page. `/plan-issue
<issue#> comments` (or "process comments" at the gate) reads the threads, decides
each one (`applied`, `answered`, `declined`, `needs-human`), edits the sources,
and renders the next revision with:

```bash
plan-review --slug <NNN>-<slug> --note "..." --comments <file.json>
```

where the file is a JSON array, one object per thread:

```json
[{"thread": "<thread id>", "author": "<display name>", "where": "AC-1 / Design: Sequence / diff line",
  "comment": "<what they asked>", "disposition": "applied",
  "response": "Export budget raised to 15 s in AC-1."}]
```

`disposition` must be one of the four, and `response` must say what was done or
why not; the script refuses the file otherwise. The page shows the table at the
top of **Changes** and again under that revision in **Revisions**, so each comment
sits beside the diff that answered it. Threads sent to Claude get a reply on the
page; finished ones are resolved.

Comments the human sends to Claude arrive live only in the local session that
created the artifact, while it is open (tested: a second local session that
called `watch` did not receive them). The comments step still calls `watch`,
which arms live delivery for a cloud session. Anywhere else, comments wait on
the page until the next "process comments", which reads them all.

Other uses:
- `plan-review --slug <slug> --lint`: check the Gherkin only.
- `plan-review --slug <slug> --scenarios`: print the scenarios (id, priority,
  layer, name, line) as JSON. Build and QA use this list rather than re-reading
  the prose.
