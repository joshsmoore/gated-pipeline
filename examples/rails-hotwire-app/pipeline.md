# Pipeline profile

<!--
A worked example: the profile of the Rails app this pipeline was extracted from.
It is a Rails 8 + Hotwire app with ViewComponent and Lookbook, run locally in
docker compose (one stack per git worktree), deployed to a PaaS that auto-deploys
the default branch. Copy what fits; the template in `templates/pipeline.md`
explains every entry.
-->

## Project rules

- Rules file: `CLAUDE.md`
- Supporting docs the planner should read before non-trivial work:
  `docs/architecture.md`, `docs/testing.md`, `docs/view-layer.md`, `docs/decisions.md`

## Commands

- Boot the dev stack: `bin/dev-up`
  <!-- Boots detached, picks a free host port per worktree, runs db:prepare. -->
- Resolve the app's base URL: `echo "http://localhost:$(docker compose port web 3000 | cut -d: -f2)"`
- Run a command inside the stack: `docker compose exec -T web`
- Fast verification (targeted tests): `docker compose exec -T web bundle exec rspec {files}`
- Full test suite: `docker compose exec -T web bundle exec rspec`
- Lint changed files: `docker compose exec -T web bundle exec rubocop {files} && docker compose exec -T web bundle exec erb_lint {files}`
- Quality gate: `bin/metrics gate`
  <!-- Lint, specs with coverage, changed-line coverage and surviving mutants on
  changed lines; complexity and duplication reported only. -->
- Stop the dev stack: `docker compose down`

## Prod contracts

- **Blob storage** — any Active Storage read/write. Local disk works; production
  uses an S3-compatible bucket because the host's filesystem is ephemeral. A plan
  that stores files must name the bucket env vars and confirm they are set.
- **PDF rendering** — must go through the `DocumentGenerator` adapter. It drives
  headless Chrome in-process, so the deploy image must ship Chrome; the local stack
  can hide a missing browser.
- **Auth** — a hosted auth provider; never Devise or `has_secure_password`. User
  creation on the provider side is asynchronous, so data that must exist at signup
  cannot assume the user record is already there.
- **Environment variables** — a new ENV key must be added to the host's dashboard
  (secrets not synced from the repo) and have a working local default.
- **Migrations** — UUID primary keys on every table; additive and reversible, or an
  explicit data/rollback plan. The host runs `db:migrate` pre-deploy, so code must
  not need a column the same deploy creates without a guard.
- **Background work** — anything over ~500ms is a Solid Queue job. No Redis or Sidekiq.
- **Shared resume-template contract** — templates are Mustache files shared by the
  server-side PDF and the client-side preview; a shipped template version is never
  edited in place.

## Architecture review

- Skeleton review command: `./uml`
- PR review command: `./uml --pr {pr}`
- Layering policy: `examples/app.policy.edn` (inner first: values → models →
  operations → streams/broadcasts → components → controllers)

## Shared surfaces

- `app/views/layouts/**`
- `app/components/layout/**` (app shell, navbar)
- `app/components/ui/**` (primitives every page renders)
- `app/javascript/utils/autosave_*.js`
- `app/assets/tailwind/application.css` (design tokens)

## Specs

- End-to-end / system specs: `spec/system/`
- Request / integration specs: `spec/requests/`
- Run acceptance specs: `docker compose exec -T web bundle exec rspec {files}`
  (system specs drive Playwright through Capybara; each example's
  description starts with its scenario reference, feature number and id, e.g.
  `it "042/AC-3: retries the export"`)
- Known flakes (not regressions, don't block on them): two client-side-render
  examples in `spec/system/live_preview_spec.rb` fail on a freshly created local
  stack; CI is green.

## Critical flows

- **Anonymous draft** — a visitor builds one resume without signing up. Re-drive:
  first-draft create and edit; an attempted second draft redirects to the existing
  draft with a sign-up notice; a gated action (export, share) redirects to sign-in
  and keeps the draft; signing up claims the draft. Specs that must exist:
  `spec/requests/anonymous_flow_spec.rb`, `spec/requests/anonymous_claim_spec.rb`.

## UI

- Component preview URL: `{base_url}/lookbook/preview/{group}/{component}/{scenario}`
- UI rules the visual gate checks: colors come from design tokens only (no raw
  palette classes); every button renders through `Ui::ButtonComponent`; one icon
  set (Heroicons); new primitives come from pasted vendor markup, never invented.

## Issue tracker

- Issue types: Bug, Feature, Code Improvement
- GitHub Project: `<number> --owner <org>`

## Branching

- Default branch: `main`
- Worktree directory: `.claude/worktrees`
- Phase size target (net reviewable lines): 300
- Phase size hard limit: 400

## Evidence

- Local screenshot directory (gitignored): `tmp/qa-evidence`
- Guard that blocks committed screenshots: `bin/check-no-evidence-images`
