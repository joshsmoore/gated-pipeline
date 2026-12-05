# Attaching screenshots to the issue

Screenshots are **never committed**. They are captured into the gitignored local
screenshot directory named in the pipeline profile's **Evidence** section
(`.claude/pipeline.md`; default `tmp/qa-evidence`), under
`<evidence-dir>/<NNN>-<slug>/`, and attached to the feature's **originating GitHub
issue** as real GitHub attachments, so no PR diff carries binary evidence. If the
profile's **Evidence → Guard that blocks committed screenshots** names a guard, it
blocks any image tracked under `specs/*/qa-evidence/`; if it is `none`, nothing
local stops a commit, so the rule is yours to keep.

Used by `qa-runner` (acceptance evidence) and `/implement-phase`
(`/gated-pipeline:implement-phase`) Gate 5 (the phase smoke screenshot).
Per-task visual-gate captures (the profile's **UI** section) are working files and
are not attached.

Text evidence (logs, probe output, a seed script) may still be committed under
`specs/<NNN>-<slug>/qa-evidence/`. Only images are banned.

## Why the browser

GitHub has no API for uploading a file into an issue comment. The only way to
mint a `https://github.com/user-attachments/assets/<uuid>` URL is the web UI's
file input, so the upload goes through a browser MCP (Playwright, or any browser
tool with a file-upload action). The comment itself is then posted with `gh`,
which keeps its body deterministic.

## Procedure

1. **Capture** each screenshot to an absolute path under
   `<worktree>/<evidence-dir>/<NNN>-<slug>/<scenario-slug>.png`. Confirm the first
   file landed there: browser tools often default to the main checkout root.

2. **Open the issue** — navigate the browser to
   `https://github.com/<owner>/<repo>/issues/<n>` (owner/repo from
   `gh repo view --json nameWithOwner`).
   - On a private repo, a signed-out browser gets **"Page not found"** or the
     sign-in page. That is a named blocker: STOP and ask the human to sign in to
     GitHub in the browser window the tools drive, then retry. Do not work around it.

3. **Upload** — in the "Add a comment" box, click the attach control ("Paste, drop,
   or click to add files"; find it with a page snapshot / find tool, never a
   remembered selector) and hand the file chooser the absolute paths with the
   browser's file-upload action (e.g. `browser_file_upload`). Send at most 10
   files per batch.

4. **Wait and read the URLs** — each file first appears in the comment textarea as
   an `Uploading <name>…` placeholder, then as `![<name>](https://github.com/user-attachments/assets/<uuid>)`
   or an `<img … src="https://github.com/user-attachments/assets/<uuid>">` tag. Poll
   the textarea value with the browser's evaluate / JavaScript action until no
   `Uploading` placeholder remains, then read it. Assert one attachment URL per
   uploaded file; a count mismatch is a failed upload — retry that batch, do not
   post a partial set.

5. **Do not submit in the browser.** Clear the textarea (so no stale draft is left
   on the issue) and post with `gh`:
   ```bash
   gh issue comment <n> --body-file <evidence-dir>/<NNN>-<slug>/comment.md
   ```
   An attachment URL stays valid once uploaded, whether or not the browser comment
   was submitted. The body is:
   ```markdown
   ## QA evidence — <NNN>-<slug> @ <short sha>   <!-- or: Phase <N> smoke -->

   | Scenario | Result |
   |---|---|
   | <scenario> | PASS |

   ### <scenario>
   ![<scenario-slug>](https://github.com/user-attachments/assets/<uuid>)
   ```
   One comment per run. A re-run posts a new comment; it never edits an old one.

6. **Record the comment URL** (`gh issue comment` prints it) wherever the run's
   report points at evidence — `QA-REPORT.md`, or the phase's closing summary.
   Reports cite the comment URL, never a local evidence-dir path.

## If the upload cannot be done

Report it as `evidence: NOT ATTACHED — <reason>` and leave the files in
`<evidence-dir>/<NNN>-<slug>/`. It does not change a PASS/FAIL verdict, and it is
never a reason to commit the images instead.
