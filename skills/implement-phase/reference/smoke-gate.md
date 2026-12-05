# Visual + smoke gates

Two related gates. The **per-task visual gate** (§3 step 3) checks one component in
isolation. The **phase-level integrated smoke** (§4 Gate 5) checks the assembled phase
in the real app. Both are needed: isolated green does not imply integrated green.

Every host-side URL uses the **full `BASE_URL` resolved in §1** (the profile's
**Commands → Resolve the app's base URL**). Parallel worktrees run separate stacks on
separate ports; a hard-coded port in a worktree whose stack listens elsewhere drives
*another worktree's* stack, so the gate asserts against code you never changed.

---

## Per-task visual gate (§3 step 3)

Applies only when the profile's **UI → Component preview URL** is not `none`; if it is
`none`, skip this gate and say so in the summary.

For any task that adds or changes a UI component, view, or component preview, run
this gate on the new/changed preview(s) BEFORE committing — the VISUAL counterpart to
the non-visual verification command. Screenshot each meaningful state's preview at the
profile's **UI → Component preview URL** pattern (with `{base_url}` = BASE_URL and the
component / scenario filled in), read it, and judge:

- **BLANK** — empty, near-empty, or only chrome (a closed dialog, a collapsed
  fixed/hidden root, a missing stub field that raised a template error).
- **DIFF** — does not match the feature's design reference (read in §2), when one
  exists.

Either verdict is treated **EXACTLY like a RED verification**: do NOT commit. Fix the
component or its preview, re-run the verification command, and re-gate. Loop until the
render PASSES.

Also check the change against the profile's **UI → UI rules the visual gate checks**
(for example: one icon set only, primitives adopted from the project's real component
source rather than fabricated, colors from design tokens rather than raw palette
values). A violation is a DIFF — fix before commit. If that entry is `none`, judge
BLANK/DIFF only.

Non-UI tasks (models, operations, services, JS-only, routes, migrations) skip this.

### Screenshot output trap
Browser-automation screenshots (e.g. Playwright) default to landing in the **main
checkout root**, not the worktree — leaving stray untracked files that a
dangerous-command guard may then block you from cleaning up. Direct every screenshot
into the worktree's gitignored scratch area — the profile's **Evidence → Local
screenshot directory** (`<dir>/<slug>/` for evidence worth keeping; a sibling scratch
dir for throwaway gate captures) — and confirm after the first capture that the file
actually landed where you pointed it. Screenshots are never committed; if the
profile's **Evidence → Guard that blocks committed screenshots** names a guard, it
enforces that.

### Preview registration drift
A preview that references a retired slug or an unregistered component fails only when
something render-gates it. If this phase retires or renames anything a preview
references, grep the previews for the old name before committing.

---

## Phase-level integrated smoke (§4 Gate 5)

Run once per phase, after all tasks are committed and Gates 1–4 are clean.

1. **Confirm the stack is up and healthy** at `BASE_URL` (boot it with the profile's
   **Commands → Boot** if not; if that entry is `none`, skip this gate, record "no dev
   stack — smoke skipped", and say so in the summary).
   If the phase touches background work, **confirm the background-job worker is
   alive** — a dead worker looks exactly like a broken job, and a boot race can leave
   a real request hung indefinitely on a spinner. Check the worker before blaming the
   code.

2. **Identify this phase's user-reachable path** from `tasks.md` / `plan.md` /
   `spec.md`: the page or flow a human would open to see this phase's work.

3. **Drive it in a real browser** (Playwright or the browser tools you have) and assert
   BOTH halves:
   - **The new affordance renders** — present in the DOM, visible (not
     zero-size/`hidden`/behind an overlay), and interactive if it should be.
   - **The pre-existing view still works** — the surface the change mounted into
     renders and its prior affordances are still reachable. This half is what catches
     the card-hides-the-form class of bug.

4. **Reload-safe state.** If the phase pushes anything to the page after load
   (websocket / broadcast / streamed updates), assert the target it updates actually
   exists AND that the state renders correctly **on a fresh page load**, not only after
   the push. An update without a rendered target is a recurring blind spot: a plan can
   assume a container exists that never did, and the gap surfaces only at end-to-end
   testing.

5. **Capture a screenshot** into the profile's **Evidence → Local screenshot
   directory** under `<slug>/` (see the trap above) as the phase's visual evidence,
   **attach it to the feature's issue** as a "Phase <N> smoke" comment per
   `${CLAUDE_PLUGIN_ROOT}/reference/issue-attachments.md`, and
   reference the comment URL in the §7 summary and the phase PR body. It is not
   committed and not added to the PR.

A failure here is a blocker exactly like a RED verification: fix as its own commit,
re-verify, re-smoke. If the phase has no user-reachable surface (pure
model/operation/migration work), record "no reachable surface — smoke N/A" and
continue.

**Scope note.** This is a smoke drive, not acceptance QA. It asks "is this phase's work
reachable and non-breaking?" — one path, both halves. The full cross-phase user journey
and the 🟡 manual UAT items belong to `/qa-feature`
(`/gated-pipeline:qa-feature`), which runs once the whole feature
is assembled. Do not expand this gate into acceptance testing; a phase is deliberately
an incomplete slice, and failures against criteria a later phase completes are correct
but useless noise.
