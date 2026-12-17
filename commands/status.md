---
description: Report where a feature is in the implementation pipeline — planning done? adversary ran? phase/task status, QA verdict, PR state — by aggregating specs/<slug>/ artifacts + the activity log. Read-only; runs claude-status and narrates the result with a suggested next action.
---

# /status

`/status` (`/gated-pipeline:status`) shows the current state of a feature's
run through the `/plan-issue` → `plan-adversary` → `/build-feature` (or
`/implement-phase`) → `/qa-feature` pipeline. This command does NOT change
anything — it reads the artifacts the workflow already writes and the hook
activity log, then explains where things stand and what's next.

Read `.claude/pipeline.md` (the pipeline profile). If it's missing, stop and tell
the user to copy the plugin's `templates/pipeline.md` there.

`$ARGUMENTS`: an optional feature slug (e.g. `012-csv-export`). If omitted, the
feature is auto-detected from the git branch (`feature/<slug>` / `phase/<slug>-pN`)
or the most-recently-touched `specs/` dir.

## Steps

1. **Run the reporter** (it also refreshes `specs/<slug>/status/status.html` +
   `status.json`, and hits `gh` for live PR/issue state):

   ```
   claude-status $ARGUMENTS
   ```

   If it prints "no feature detected", ask the user which slug they mean (list
   `specs/*/` dirs, and for approved features the ones in their worktrees:
   `git worktree list`, then `<worktree>/specs/*/`) and re-run with it.

2. **Read the structured detail** for anything the terminal summary truncates —
   `specs/<slug>/status/status.json` (phases/tasks, adversary verdict + blocker/
   concern counts, activity).

3. **Narrate the state** concisely for the user, covering:
   - Lane, issue, and whether **planning** is done (plan.md / spec.md present).
   - Whether the **adversary** ran and its verdict (+ any blocker/concern counts).
   - **Phase/task** progress — which phase is in flight, the X/Y task counts. On
     SKELETON: whether the skeleton was approved and the build state.
   - **QA** verdict and **PR** state (feature→default branch + phase PRs).
   - The **activity** summary (tool-call volume, top Bash/MCP calls, subagents).

4. **Suggest the next pipeline action**, e.g.:
   - plan approved on SKELETON, no skeleton state → "run `/build-feature`"
   - skeleton approved, no build state → "resume `/build-feature`"
   - build stated, no QA → "review with the profile's **Architecture review → PR
     review command** (or the PR diff if it is `none`), then run `/qa-feature`"
   - planning done but no approval recorded → "approve the plan"
   - plan approved on a phased lane → "ready for `/implement-phase`"
   - a phase partly done → "resume phase N (T0xx next)"
   - all phases done, no QA → "run `/qa-feature`"
   - QA READY, no PR → "open the feature → default-branch PR"

Keep it tight — a short status readout plus one recommended next step, not a wall
of text. Point the user at `specs/<slug>/status/status.html` for the visual view.
