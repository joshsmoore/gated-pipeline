#!/usr/bin/env bash
# emit-telemetry.sh — explicit, worktree-scoped telemetry for /implement-phase.
#
# WHY THIS EXISTS. Telemetry has broken silently three times (013, 014, 016):
# activity.jsonl froze mid-planning and whole implementation + QA runs left zero
# trace, so retrospectives could not measure implementation friction at all. Two
# root causes, both addressed here:
#
#   1. It relied on PreToolUse/Stop HOOKS, whose failures are invisible by design
#      (they exit 0 on any problem so they never block a tool call). This script is
#      called EXPLICITLY by the skill and FAILS LOUDLY.
#   2. The hook guesses the feature slug from the branch and falls back to the
#      most-recently-modified specs/ dir — so a concurrent session in another
#      worktree got stamped with this feature's slug (~half of 014's 136 events).
#      Here the slug is REQUIRED and never inferred; a mismatch with the branch is
#      reported, and a nonexistent specs/<slug> is a hard error, never a fallback.
#
# Usage:
#   emit-telemetry.sh --slug <slug> --event <name> [--detail "<text>"] [--regen] [--assert]
#
#   --slug     REQUIRED. Feature slug; specs/<slug>/ must exist.
#   --event    REQUIRED. phase_start | task_blocked | phase_pushed | phase_complete | <any>
#   --detail   Free text (truncated to 500 chars). Never file bodies.
#   --regen    Regenerate status.{json,html} via bin/claude-status --write.
#   --assert   Verify this run actually left telemetry; exit 1 if not.
#
# Exit codes: 0 ok · 1 assertion failed · 2 usage/environment error.

set -uo pipefail

SLUG="" EVENT="" DETAIL="" REGEN=0 ASSERT=0

while [ $# -gt 0 ]; do
  case "$1" in
    --slug)   SLUG="${2:-}"; shift 2 ;;
    --event)  EVENT="${2:-}"; shift 2 ;;
    --detail) DETAIL="${2:-}"; shift 2 ;;
    --regen)  REGEN=1; shift ;;
    --assert) ASSERT=1; shift ;;
    -h|--help) sed -n '1,30p' "$0"; exit 0 ;;
    *) echo "emit-telemetry: unknown argument: $1" >&2; exit 2 ;;
  esac
done

[ -n "$SLUG" ]  || { echo "emit-telemetry: --slug is REQUIRED (never inferred)" >&2; exit 2; }
[ -n "$EVENT" ] || { echo "emit-telemetry: --event is REQUIRED" >&2; exit 2; }

# Worktree root — in a git worktree this is the worktree, which is what we want.
PROJ=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "emit-telemetry: not inside a git repository" >&2; exit 2; }

FEATURE_DIR="$PROJ/specs/$SLUG"
[ -d "$FEATURE_DIR" ] || {
  echo "emit-telemetry: specs/$SLUG does not exist under $PROJ" >&2
  echo "  Refusing to fall back to another feature dir — a wrong slug pollutes" >&2
  echo "  another feature's telemetry. Pass the correct --slug." >&2
  exit 2; }

STATUS_DIR="$FEATURE_DIR/status"
LOG="$STATUS_DIR/activity.jsonl"
MARKER="$STATUS_DIR/.implement-phase-run"
mkdir -p "$STATUS_DIR" || { echo "emit-telemetry: cannot create $STATUS_DIR" >&2; exit 2; }

BRANCH=$(git -C "$PROJ" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
NOW_ISO=$(date -u +%Y-%m-%dT%H:%M:%SZ)
NOW_EPOCH=$(date -u +%s)

# Branch/slug agreement is advisory — worth surfacing, never a silent mismatch.
case "$BRANCH" in
  feature/*) bslug="${BRANCH#feature/}" ;;
  phase/*)   tmp="${BRANCH#phase/}"; bslug="${tmp%-p[0-9]*}" ;;
  *)         bslug="" ;;
esac
if [ -n "$bslug" ] && [ "$bslug" != "$SLUG" ]; then
  echo "emit-telemetry: WARNING branch '$BRANCH' implies slug '$bslug' but --slug is '$SLUG'" >&2
fi

mtime_of() {  # portable mtime → epoch
  if stat -f %m "$1" >/dev/null 2>&1; then stat -f %m "$1"
  else stat -c %Y "$1" 2>/dev/null || echo 0; fi
}

# ---------------------------------------------------------------- append event
DETAIL=$(printf '%s' "$DETAIL" | tr '\n' ' ' | cut -c1-500)

if command -v jq >/dev/null 2>&1; then
  record=$(jq -nc \
    --arg ts "$NOW_ISO" --arg event "$EVENT" --arg slug "$SLUG" \
    --arg detail "$DETAIL" --arg branch "$BRANCH" --arg worktree "$PROJ" \
    '{ts:$ts, event:$event, source:"implement-phase", slug:$slug,
      detail:$detail, branch:$branch, worktree:$worktree}')
else
  echo "emit-telemetry: WARNING jq not found — writing hand-escaped JSON" >&2
  esc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'; }
  record=$(printf '{"ts":"%s","event":"%s","source":"implement-phase","slug":"%s","detail":"%s","branch":"%s","worktree":"%s"}' \
    "$(esc "$NOW_ISO")" "$(esc "$EVENT")" "$(esc "$SLUG")" \
    "$(esc "$DETAIL")" "$(esc "$BRANCH")" "$(esc "$PROJ")")
fi

if ! printf '%s\n' "$record" >> "$LOG"; then
  echo "emit-telemetry: FAILED to append to $LOG" >&2
  exit 2
fi
echo "emit-telemetry: recorded $EVENT → specs/$SLUG/status/activity.jsonl"

# phase_start opens the run window that --assert later measures against.
if [ "$EVENT" = "phase_start" ]; then
  printf '%s %s\n' "$NOW_EPOCH" "$NOW_ISO" > "$MARKER"
fi

# ------------------------------------------------------------------- --regen
STATUS_BIN="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/../../.." && pwd)}/bin/claude-status"
if [ "$REGEN" -eq 1 ]; then
  if [ ! -f "$STATUS_BIN" ]; then
    echo "emit-telemetry: WARNING bin/claude-status not found — status.json NOT regenerated" >&2
  elif ! command -v ruby >/dev/null 2>&1; then
    echo "emit-telemetry: WARNING ruby not on PATH — status.json NOT regenerated" >&2
  else
    # --write is what actually persists status.{json,html}; without it the command
    # only prints and silently leaves the files stale.
    if ruby "$STATUS_BIN" "$SLUG" --write >/dev/null 2>&1 \
       || ruby "$STATUS_BIN" --write >/dev/null 2>&1; then
      echo "emit-telemetry: regenerated status for $SLUG"
    else
      echo "emit-telemetry: WARNING bin/claude-status --write failed — status.json may be stale" >&2
    fi
  fi
fi

# ------------------------------------------------------------------ --assert
if [ "$ASSERT" -eq 1 ]; then
  failures=0
  note() { echo "emit-telemetry: ASSERT FAIL — $1" >&2; failures=$((failures+1)); }

  [ -s "$LOG" ] || note "activity.jsonl missing or empty at specs/$SLUG/status/"

  if [ -f "$MARKER" ]; then
    start_epoch=$(cut -d' ' -f1 "$MARKER")
    start_iso=$(cut -d' ' -f2 "$MARKER")

    if command -v jq >/dev/null 2>&1 && [ -s "$LOG" ]; then
      run_events=$(jq -rs --arg since "$start_iso" \
        '[.[] | select(.source=="implement-phase" and .ts>=$since)] | length' \
        "$LOG" 2>/dev/null || echo 0)
    else
      run_events=$(grep -c '"source":"implement-phase"' "$LOG" 2>/dev/null || echo 0)
    fi
    [ "${run_events:-0}" -ge 2 ] || \
      note "only ${run_events:-0} implement-phase event(s) since $start_iso (expected phase_start + phase_complete at minimum)"

    STATUS_JSON="$STATUS_DIR/status.json"
    if [ -f "$STATUS_JSON" ]; then
      [ "$(mtime_of "$STATUS_JSON")" -ge "$start_epoch" ] || \
        note "status.json is older than this phase run — it was not regenerated"
    else
      note "status.json missing at specs/$SLUG/status/"
    fi
  else
    note "no run marker — phase_start was never emitted, so this run is untracked"
  fi

  if [ "$failures" -gt 0 ]; then
    echo "emit-telemetry: $failures assertion(s) failed. This phase left incomplete telemetry;" >&2
    echo "  the retrospective will be blind to it. Report this in the phase summary." >&2
    exit 1
  fi
  echo "emit-telemetry: assertions passed — telemetry for $SLUG is present and fresh"
fi

exit 0
