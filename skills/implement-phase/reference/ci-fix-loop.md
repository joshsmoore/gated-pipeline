# §6 Verify CI and fix failures

The per-task loop and the §4 gates run against the LOCAL verification command and a
local review. CI runs the full suite in the real environment and surfaces failures a
local run misses: environment-specific tests, untracked files, full-suite
interactions, slower integration/system specs. Confirm CI after the §5 push and fix
anything this phase broke — BEFORE the closing summary, so "phase complete" reflects
CI reality, not just local gates.

## 1. Wait for CI to conclude
Resolve the branch HEAD SHA (local git), then poll the PR's check runs
(`gh pr checks <pr>`, or a GitHub MCP server if you have one) until every required check has a terminal conclusion
(`success` / `failure` / `cancelled` / `timed_out`) — not `queued` / `in_progress`.
Use a bounded poll (~30s between checks, with a sane cap). If checks never start or
never conclude within the cap, STOP and report rather than spinning.

**A green check is not proof a gate ran.** If a required check is a gate that should
produce an artifact (a posted review comment, an uploaded report), confirm the artifact
exists. A job whose tool calls were auto-denied by the permission allowlist exits green
having done nothing, and that can go unnoticed for many runs. Non-zero permission
denials in a headless job are a failure signal even when the exit code is 0.

## 2. If all required checks are green
Proceed to §7. Note in the summary that CI is confirmed green.

## 3. If any required check failed
Treat each fix as its own task under §3 discipline:

- **Diagnose.** Fetch the failing job's logs with `gh run view <run-id> --log-failed`
  (Bash), scoped to the failed run for this branch HEAD. Identify the root cause and
  the file(s)/task it maps to.
- **Fix.** Non-trivial → dispatch `task-implementer`
  (`subagent_type: "gated-pipeline:task-implementer"`) with the failure context (the
  failing check, the log excerpt, the target file(s), the verification command).
  Trivial → edit directly.
- **Verify green locally (authoritative).** Re-run the verification command(s). If the
  CI failure is locally reproducible, confirm the fix resolves it locally. Do NOT
  commit on RED.
- **Commit (one per fix).** `git commit -m "fix(<scope>): <ci failure summary>"`. One
  commit per logical fix; never batch unrelated fixes.
- **Re-run the §4 gate that would have caught it**, if any — a CI failure that Gate 3
  or 4 should have caught locally means that gate needs widening for the next phase;
  note it in the summary.
- **Push.** CI re-runs on the new HEAD.
- **Re-poll.** Return to step 1 and loop until green.

## 4. Stop conditions (surface, don't spin)
- **Not caused by this phase** — pre-existing red on base, a known-flaky check, an
  infra/CI outage. Do NOT open-endedly chase it. Record it, flag it as known-red in the
  summary's UAT section, and proceed to summarize.
- **A step budget that fails with zero test failures** (a suite step timing out clean)
  is an infra signal, not a code signal — rerun once, and if it passes, record the
  budget as a follow-up rather than "fixing" code that was never broken.
- **Ambiguous, needs a product decision, or cannot reach green within a reasonable
  retry budget (≈3 attempts on the same check):** STOP, surface the failing check + a
  log excerpt + what you tried, and leave changes for the human.
- **§0 safety still holds:** never force-push, never flip the PR ready mid-fix-loop
  (that decision is §7's), push only to the resolved work branch.
