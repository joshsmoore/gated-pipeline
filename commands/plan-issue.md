---
description: Orchestrate planning for a GitHub issue — route the lane (SKELETON by default; phased LIGHT/HEAVY when the issue opts out), produce the plan, run the adversarial review, log every decision to an auditable run-log, then HALT for your approval. On approval, sets up the feature branch and STOPS — you invoke /build-feature (or /implement-phase per phase on a phased lane). Never writes code itself.
---

# /plan-issue

Turn a GitHub issue into an **approved plan**, ready for the implementation runner
(`/plan-issue`, `/gated-pipeline:plan-issue`). This command owns routing,
planning, adversarial review, and the approval gate. It **never writes feature
code** and it **never starts implementation without explicit approval**.

Read `.claude/pipeline.md` (the pipeline profile). If it's missing, stop and tell
the user to copy the plugin's `templates/pipeline.md` there.

`$ARGUMENTS` (required): a GitHub issue number or URL.

## Tooling
- **Issue + PR reads/writes:** `gh` (`gh issue view --comments`, `gh api`); a
  GitHub MCP server, if you have one, is a fine alternative.
- **Issue attachments:** download with `gh api` / `curl -fL` (so private-repo
  auth carries) into the feature dir; read images/PDFs with the native `Read`
  tool (and the `pdf`/`docx`/`xlsx`/`pptx` skills for office files).
- **File reads/writes** (run-log, plan artifacts, `tasks.md`): the native
  Read/Write/Edit tools.
- **Local git** (branch creation): raw Bash.

## Design contract (do not violate)
- **Auto-route the lane, but never silently.** Every routing decision is written to
  the run-log with the evidence that drove it (this is the human's correction
  surface). The human can override by editing the run-log's lane line and re-running.
- **Halt at the plan.** Present the plan + phase decomposition + adversary findings,
  then STOP. Approval is a separate human turn. Never approve-and-implement in one move.
- **SKELETON is the default.** One branch, one PR, reviewed as architecture (with
  the profile's **Architecture review** tools, or the diff and the plan's layer list
  when those are `none`). A phased lane needs a stated reason from §2's opt-out list.
- **On the phased lanes, phasing is driven by LOC.** Target the profile's
  **Branching → Phase size target** net reviewable lines per phase (default ~300;
  exclude generated files/lockfiles); split any phase projected past the **Phase
  size hard limit** (default ~400). A light-lane feature can still be 4+ phases.

---

## 1. Fetch and read the issue
- Resolve the repo (`owner/repo`) and fetch the issue via `gh`: title, body,
  labels, linked PRs.
- **Read EVERY comment, not just the issue body.** Fetch all comments and read
  them in full as part of the design — they routinely carry clarifications,
  scope changes, revised acceptance criteria, and decisions that supersede the
  original body. Later comments win when they conflict with the opening text;
  note any such supersession in the run-log. Comments are also a primary source
  of attachments (see next bullet).
- **Download every attached file and read it as part of the design.** Scan the
  issue body AND every comment for attachment/asset URLs — GitHub uploads
  (`https://github.com/user-attachments/assets/…`, `…/<owner>/<repo>/assets/…`,
  `…/files/…`), inline image markdown/HTML (`![](…)`, `<img src=…>`), and any
  linked design/spec files. For each one:
  - Download it into `specs/<NNN>-<slug>/attachments/` (create the dir if needed)
    via `gh api <path> > file` or `curl -fL` so private-repo auth carries.
  - Read the downloaded file and fold its content into the plan: images/PDFs via
    the native `Read` tool; `.docx`/`.xlsx`/`.pptx` via the matching skill;
    text/markdown/code directly. Treat these as first-class design input, not
    decoration — a mockup or spec attachment often defines the acceptance criteria.
  - **If a download fails** (404, auth error, expired/redirected asset URL, or the
    file can't be read), do NOT proceed on guesswork. Collect every URL that
    failed, then STOP and ask the human to fetch those files and hand them to you
    (drop them in `specs/<NNN>-<slug>/attachments/` or paste them) before planning
    continues. List the exact failing URLs so they know what's missing.
- Read the profile's **Project rules → Rules file** (hard rules + any
  active-feature context) and any supporting docs it lists.
- If the issue is empty, missing, or too vague to score, STOP and ask the human to
  flesh it out rather than guessing.

## 2. Route the lane
**Default: SKELETON.** Opt out to a phased lane only if the issue is one of these,
and cite which in the run-log:
- a large mechanical sweep, where there is no architecture to review
- work that must deploy in separate steps (for example, expand then contract a schema)
- work that can't be drawn as a skeleton

Small UI fixes stay SKELETON with `Stop A: skip`, because they add no new classes.
Trivial changes belong in `/quick`.

**Score both axes below on every lane.** On SKELETON they add to the plan and don't
change the lane:
- **Blast radius trips:** add a spike for whatever is unknown, and check the prod
  steps against prod rather than assuming them.
- **Ambiguity trips:** write a `spec.md` (via `/speckit-specify` if Spec Kit is
  installed; otherwise by hand following the same headings) only if the design is
  truly open or a non-technical stakeholder needs a durable spec. Otherwise settle it
  in the plan's design points.

On an opt-out, the axes pick the phased lane: **either axis tripping → HEAVY**,
neither → LIGHT.

**Blast radius** (does it introduce or change a prod/external contract?). HEAVY if
the issue touches any of:
- Any entry in the profile's **Prod contracts** (use each entry's "how to spot it";
  cite the entry by name in the run-log).
- A new ENV var or deploy config.
- A non-additive migration (drop/rename/backfill) or a cross-cutting schema change.
- Storage, auth, or a shared contract many features render through (see the
  profile's **Shared surfaces**).
- A new external service / HTTP integration.

**Ambiguity** (are there unresolved design decisions?). HEAVY if:
- No clear acceptance criteria, or multiple plausible designs.
- "redesign" / "migrate" / "contract" / "rework" framing.
- Touches multiple subsystems (model + view + JS + jobs) with non-obvious wiring.
- A non-technical stakeholder needs a durable spec to follow along.

If **neither** axis trips → **LIGHT**.

> NOTE: between LIGHT and HEAVY, lane decides *planning ceremony only*. A LIGHT verdict
> does NOT mean small — a mechanical 1,500-line feature is LIGHT but still gets phased
> per §4.

## 3. Open the run-log (audit trail — do this BEFORE planning)
- Determine the feature dir: `specs/<NNN>-<slug>/` (next sequence number; slug from
  the issue title). Create it if absent. **Every lane gets a
  feature dir** so the run-log and plan live in one place.
- Write `specs/<NNN>-<slug>/orchestration-log.md` (append-only across re-runs) with:
  - Issue ref (number + title + URL).
  - **Blast-radius score**: HEAVY/clear, and the specific signal(s) that drove it
    (cite the issue text / the contract touched) — or "clear: no prod contact."
  - **Ambiguity score**: HEAVY/clear, with the driving evidence.
  - **Lane chosen** + a one-line rationale (for a phased lane, the opt-out reason).
  - A timestamped entry header for this run (re-runs append, never overwrite — so a
    mis-route stays visible alongside its correction).
- **State the routing as machine-readable fact — do not leave it to be re-read
  out of your prose.** Immediately after writing the log entry:
  ```bash
  claude-state --slug <NNN>-<slug> --gate plan --assert \
    --set lane=<SKELETON|LIGHT|HEAVY> \
    --json '{"issue":{"number":<n>,"title":"<title>","url":"<url>"}}'
  ```
  `claude-status`, `/status` and `/wrap-up`'s permanent `run-record.json` all
  read this file in preference to parsing the log. Tooling that parses prose gets
  it wrong (a null lane against a log that plainly says HEAVY). The log stays the
  human narrative; this is the record the tooling is entitled to trust.

## 4. Produce the plan
**SKELETON lane:** write `plan.md` from
`${CLAUDE_PLUGIN_ROOT}/skills/build-feature/reference/plan-template.md`, using an
earlier SKELETON feature's `specs/*/plan.md` as a worked example if the repo has
one. Re-derive every "verified fact" from the code. There is no `tasks.md` and no phase split. If the estimate is
over ~4,000 lines, flag it at the approval gate; it is a warning, not a stop.

**LIGHT lane:** produce a lightweight `plan.md` (approach, files touched, risks) —
no full Spec Kit ceremony. Skip `spec.md`/`contracts/` unless a gap demands one.

**HEAVY lane:** if Spec Kit is installed, run its flow — `/speckit-specify`, then
`/speckit-plan`, then `/speckit-tasks` — producing the full artifact set in the
feature dir; otherwise write `spec.md`, `plan.md` and `tasks.md` by hand following
the same headings.

**LIGHT and HEAVY — decompose into phases sized for review:**
- Break the work into phases each projected at the profile's **Phase size
  target** net reviewable lines (default ~300; ≤ the **Phase size hard limit**,
  default ~400). Estimate by counting logical units (migration, model, service,
  UI component, specs) and their rough size. A 1,500-line feature → ~5 phases.
- Prefer clean seams (migration → model → business logic → UI → wiring) AND keep
  each phase independently verifiable (its own green gate) and safe to leave
  un-merged to the default branch.
- Write the phased task list to `specs/<NNN>-<slug>/tasks.md` in the format the
  runner consumes (phase headings, `- [ ] T0NN` task lines, dependency order).
- Record the decomposition (phase list + per-phase size estimate) in the run-log.

**Every lane:**
- **Deferred / out-of-scope work** surfaced while planning (a follow-up sweep, a
  discovered bug, anything the human cuts from scope) must NOT be silently dropped or
  left as a vague TODO: note it in the plan's Out-of-scope section AND file it as its
  own issue via **`/create-issue`** (properly typed + added to the Project) so it
  re-enters the pipeline cleanly.

## 5. Adversarial review
- Dispatch the plan-adversary subagent (`subagent_type:
  "gated-pipeline:plan-adversary"`) with: the plan, the issue, and the
  proposed phase decomposition.
- Append its full findings (severity-tagged) to the run-log.
- **State the counts** (prose spelled "five" or embedded in a table is not
  machine-readable, and the reader now honestly reports `unknown` rather than a
  false `0`):
  ```bash
  claude-state --slug <NNN>-<slug> --gate plan --assert \
    --json '{"adversary":{"ran":true,"blockers":<n>,"concerns":<n>,"nits":<n>,"verdict":"<verdict>"}}'
  ```
- **Fold blockers into the plan before presenting.** For each `blocker`, revise
  `plan.md`/`tasks.md` to resolve it and note the resolution in the run-log. For
  `concern`s, either address them or record an explicit "accepted, because …"
  rationale in the log. Do not present a plan with unresolved blockers.

## 6. HALT for approval (the gate)
Present to the human, in the chat, a compact summary:
1. **Lane** chosen + the two scores and their driving evidence.
2. **The shape** — SKELETON: the architecture table, the design points, whether Stop A
   applies, and the size estimate. Phased: the N phases with one-line scope + size
   estimate each.
3. **Adversary findings** — blockers (and how each was resolved) + open concerns.
4. **Links** — the run-log and `plan.md`/`tasks.md` paths.

Then STOP and end the turn with an explicit ask: *"Approve this plan, or tell me
what to change."* Do NOT create branches, open PRs, or write feature code yet.

## 7. On approval — set up the branch + worktree, then STOP (this command never writes code)
When the human approves:
- **Create the feature integration branch and its dedicated worktree** in one step
  via Bash, where `<default>` is the profile's **Branching → Default branch** and
  `<worktrees>` its **Branching → Worktree directory** (default `.claude/worktrees`):
  `git checkout <default> && git pull && git worktree add -b feature/<NNN>-<slug> <worktrees>/<NNN>-<slug> <default>`, then push the branch and
  `cd <worktrees>/<NNN>-<slug>`. Using `git worktree add -b` is required — a
  prior `git checkout -b feature/<NNN>-<slug>` would leave the main checkout ON the
  new branch, so any subsequent `git worktree add` would fail with "fatal: branch
  already checked out". The `-b` form creates the branch directly in the worktree;
  the main checkout stays on `<default>`. If the worktree already exists (a re-run),
  skip `git worktree add` and just `cd` into it. **From here on, ALL feature work
  happens in this worktree** — the planning artifacts under `specs/<NNN>-<slug>/` are
  present here too (same branch), and `/implement-phase` cuts each phase branch from
  this checkout. This branch is the integration target; **nothing merges to
  the default branch until the whole feature is done** (keeps half-baked work
  out of the auto-deploy path).
- Record the integration branch name **and the worktree path** in the run-log.
- **State the approval and the decomposition:**
  ```bash
  claude-state --slug <NNN>-<slug> --gate plan --assert \
    --json '{"approval":{"recorded":true,"at":"<iso8601>","by":"maintainer"},
             "integration_branch":"feature/<NNN>-<slug>",
             "worktree":"<worktrees>/<NNN>-<slug>",
             "phases":[{"id":"1","title":"<title>","estimate_lines":<n>}]}'
  ```
  On SKELETON, omit `phases`.
- **STOP. Do NOT invoke the runner; do NOT write feature code.** End the turn by
  telling the human that the feature worktree is ready at
  `<worktrees>/<NNN>-<slug>` and to run, *from there*, **`/build-feature`**
  (`/gated-pipeline:build-feature`) on SKELETON, or **`/implement-phase`**
  (`/gated-pipeline:implement-phase`) on a phased lane (once per phase). This command's job ends
  at planning + the approval gate + branch & worktree setup; implementation is
  ALWAYS a separate, human-initiated invocation — including the first phase (full
  symmetry, no auto-kick).

On SKELETON, `/build-feature` opens the PR to the default branch, and `/qa-feature` then `/wrap-up`
follow it. On a phased lane, the per-phase cycle that follows (driven by the human, via `/implement-phase` run
**from the feature worktree** — not by this command):
- Run `/implement-phase` → it cuts a per-phase branch off the feature branch tip,
  opens a small draft PR **targeting the feature branch** (not the default branch), runs the
  per-task-commit loop, and halts at the phase boundary.
- Review + merge that phase PR into the feature branch; run `/implement-phase`
  again for the next phase.
- When ALL phases are merged into the feature branch, run **`/qa-feature`** — the
  feature-level acceptance gate. It drives the running app against the acceptance
  criteria and writes `QA-REPORT.md` with a READY/BLOCKERS verdict (report-only).
  BLOCKERS → fix via another `/implement-phase` fix phase, then re-run `/qa-feature`.
- Only once `/qa-feature` is READY, open the single `feature/<NNN>-<slug>` →
  default-branch PR — the one deploy.

If the human asks for changes instead of approving, revise the plan/decomposition,
append the change + reasoning to the run-log, and return to §6.
