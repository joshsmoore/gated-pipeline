#!/usr/bin/env bash
# check-test-integrity.sh — §4 Gate 3. Is this phase's green still meaningful?
#
# The per-task gate is "the verification command passes." A task-implementer can
# reach that green by deleting a spec, skipping an example, dropping an assertion,
# or adding a lint disable — and every other gate in the runner still reports PASS.
# This script makes that class of change visible and blocking.
#
# DELIBERATELY NARROW. It does NOT flag a test file changing alongside the code it
# covers: that is normal, and for coupled task groups (SKILL.md §3.5) impl and specs
# MUST change in lockstep to stay green. The blade targets WEAKENING, not CHANGING.
#
# Scoping notes (learned from false positives):
#   · Spec scanning is limited to executable test sources: code files under the
#     usual test dirs (spec/, test/, tests/, __tests__/) plus the common test
#     filename forms (*_spec.*, *_test.*, *.spec.*, *.test.*, test_*.py).
#     Component previews and fixtures often live under a test dir too — they are
#     NOT tests and are excluded.
#   · Comment lines are stripped before pattern matching, so prose containing the
#     word "skip" or "pending" cannot trip the gate.
#   · The lint-disable scan excludes *.md, so docs that merely mention a disable
#     directive (this skill's own reference files do) are not findings.
#
# Usage:  check-test-integrity.sh <base-ref>   # e.g. origin/feature/<NNN>-<slug>, or the default branch
# Exit:   0 clean · 1 findings (BLOCKER — needs explicit human sign-off) · 2 usage

set -uo pipefail

BASE="${1:-}"
[ -n "$BASE" ] || { echo "usage: check-test-integrity.sh <base-ref>" >&2; exit 2; }
git rev-parse --verify "$BASE" >/dev/null 2>&1 || {
  echo "check-test-integrity: cannot resolve base ref '$BASE'" >&2; exit 2; }

RANGE="$BASE...HEAD"
findings=0
report() { echo; echo "  ▸ $1"; findings=$((findings+1)); }

# Executable test sources only — no component previews, no fixtures, no templates.
SPEC_PATHS=()
for dir in spec test tests __tests__; do
  for ext in rb js mjs cjs ts jsx tsx py go ex exs php java kt; do
    SPEC_PATHS+=("$dir/*.$ext" "*/$dir/*.$ext")
  done
done
SPEC_PATHS+=('*_spec.*' '*_test.*' '*.spec.*' '*.test.*' 'test_*.py' '*/test_*.py')
SPEC_PATHS+=(':(exclude)*/previews/*' ':(exclude)*/fixtures/*' ':(exclude)*.md'
             ':(exclude)*.snap' ':(exclude)*.html.erb')

spec_diff=$(git diff "$RANGE" -- "${SPEC_PATHS[@]}" 2>/dev/null)
# Lint-disable directives matter anywhere EXCEPT prose docs.
full_diff=$(git diff "$RANGE" -- . ':(exclude)*.md' 2>/dev/null)

# Added / removed CODE lines: marker stripped, comment-only lines dropped.
added_code()   { printf '%s\n' "$1" | grep -E '^\+[^+]' | sed 's/^+//' \
                   | grep -vE '^[[:space:]]*(#|//|<%#)' || true; }
removed_code() { printf '%s\n' "$1" | grep -E '^-[^-]'  | sed 's/^-//' \
                   | grep -vE '^[[:space:]]*(#|//|<%#)' || true; }

spec_added=$(added_code "$spec_diff")
spec_removed=$(removed_code "$spec_diff")

echo "check-test-integrity: comparing $RANGE"

# --- 1. deleted spec files -------------------------------------------------
deleted=$(git diff --diff-filter=D --name-only "$RANGE" -- "${SPEC_PATHS[@]}" 2>/dev/null)
if [ -n "$deleted" ]; then
  report "DELETED spec files:"
  printf '%s\n' "$deleted" | sed 's/^/      /'
fi

# --- 2. removed examples ---------------------------------------------------
removed_ex=$(printf '%s\n' "$spec_removed" \
  | grep -E '\b(it|test|scenario|example|specify)[[:space:]]*[("'"'"']|^[[:space:]]*(async[[:space:]]+)?def[[:space:]]+test_|^func[[:space:]]+Test' || true)
if [ -n "$removed_ex" ]; then
  report "REMOVED examples:"
  printf '%s\n' "$removed_ex" | sed 's/^/      /' | head -20
fi

# --- 3. newly skipped / pending examples -----------------------------------
# `skip`/`pending` only at statement position; x-prefixed forms, `.skip(`/`.todo(`,
# skip decorators and Go's t.Skip are unambiguous.
added_skip=$(printf '%s\n' "$spec_added" \
  | grep -E '^[[:space:]]*(skip|pending)\b|\b(xit|xtest|xdescribe|xcontext|xspecify)[[:space:]]*[("]|\b(it|test|describe|context)\.(skip|todo)[[:space:]]*\(|@pytest\.mark\.(skip|xfail)|@unittest\.skip|\bt\.Skip(Now|f)?\(' || true)
if [ -n "$added_skip" ]; then
  report "NEWLY SKIPPED / PENDING examples:"
  printf '%s\n' "$added_skip" | sed 's/^/      /' | head -20
fi

# --- 4. net assertion loss -------------------------------------------------
# Equal-ish churn is normal refactoring; only a NET loss is a finding.
ASSERT_RE='expect\(|assert_|\bassert[[:space:](.]|\.to[[:space:]]|\.not_to[[:space:]]|\.to_not[[:space:]]|\.should\b|\bt\.(Error|Fatal)f?\('
rm_assert=$(printf '%s\n' "$spec_removed" | grep -cE "$ASSERT_RE" || true)
add_assert=$(printf '%s\n' "$spec_added"  | grep -cE "$ASSERT_RE" || true)
rm_assert=${rm_assert:-0}; add_assert=${add_assert:-0}
if [ "$rm_assert" -gt "$add_assert" ]; then
  report "NET ASSERTION LOSS: removed $rm_assert, added $add_assert"
  printf '%s\n' "$spec_removed" | grep -E "$ASSERT_RE" | sed 's/^/      /' | head -15
fi

# --- 5. new lint disables --------------------------------------------------
added_disable=$(printf '%s\n' "$full_diff" | grep -E '^\+[^+]' \
  | grep -E 'rubocop:disable|erb_lint:disable|eslint-disable|standard:disable|# *noqa' || true)
if [ -n "$added_disable" ]; then
  report "NEW LINT DISABLES (project rule: ask before adding any):"
  printf '%s\n' "$added_disable" | sed 's/^/      /' | head -20
fi

echo
if [ "$findings" -gt 0 ]; then
  cat >&2 <<'EOF'
check-test-integrity: BLOCKER — the phase weakened its own safety net.

Each finding needs EXPLICIT human sign-off; the runner must not self-approve one.
For each: either restore the coverage / drop the disable, or surface it to the
maintainer with the reason and get an explicit decision before pushing.

Note: a spec that still exists but no longer asserts anything load-bearing is the
same defect with a cleaner diff — if that applies here, tag the criterion 🟡 manual
in the phase summary, never ✅ verified.
EOF
  exit 1
fi

echo "check-test-integrity: clean — no weakened specs, no new lint disables"
exit 0
