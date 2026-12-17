#!/usr/bin/env bash
# PreToolUse hook (all tools) — append one compact line per tool call to the
# active feature's activity log:  specs/<slug>/status/activity.jsonl
#
# This is OBSERVABILITY ONLY. It never blocks, never alters the call, and prints
# nothing to stdout (so the tool proceeds normally). Failures are swallowed.
#
# What's logged: tool name, a short summary (the Bash command / a file PATH —
# never file BODIES / content, truncated to 300 chars), session id, the spawning
# subagent type if the call happened inside one, cwd, and a UTC timestamp.
#
# Feature is detected from the git branch (feature/<slug> or phase/<slug>-pN);
# falls back to the most-recently-modified specs/* dir. If no feature matches,
# logs to .claude/logs/activity.jsonl instead.

set -uo pipefail

# jq is required for safe JSON building; if absent, no-op (never break the tool).
command -v jq >/dev/null 2>&1 || exit 0

input=$(cat 2>/dev/null) || exit 0
[ -z "$input" ] && exit 0

proj="${CLAUDE_PROJECT_DIR:-$PWD}"
# Only projects that opted in with a pipeline profile are logged.
[ -f "$proj/.claude/pipeline.md" ] || exit 0

# ---- detect feature slug ----
branch=$(git -C "$proj" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
slug=""
case "$branch" in
  feature/*) slug="${branch#feature/}" ;;
  phase/*)   tmp="${branch#phase/}"; slug="${tmp%-p[0-9]*}" ;;
esac
if [ -z "$slug" ] || [ ! -d "$proj/specs/$slug" ]; then
  cand=$(ls -1dt "$proj"/specs/*/ 2>/dev/null | head -1 || true)
  [ -n "$cand" ] && slug=$(basename "$cand")
fi

# A session working in the feature's worktree (.claude/worktrees/<slug>), or in
# any directory below it, writes there: claude-status reads the checkout that
# holds the feature (lib/feature_root.rb), the current directory's nearest
# parent with specs/<slug> first, so the log has to follow it.
cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null || true)
if [ -n "$cwd" ] && [ -d "$cwd" ]; then
  wbranch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
  wslug=""
  case "$wbranch" in
    feature/*) wslug="${wbranch#feature/}" ;;
    phase/*)   tmp="${wbranch#phase/}"; wslug="${tmp%-p[0-9]*}" ;;
  esac
  dir="$cwd"
  while [ -n "$wslug" ] && [ -n "$dir" ] && [ "$dir" != "/" ]; do
    if [ -d "$dir/specs/$wslug" ]; then
      proj="$dir"
      slug="$wslug"
      break
    fi
    dir=$(dirname "$dir")
  done
fi

# ---- choose log file ----
if [ -n "$slug" ] && [ -d "$proj/specs/$slug" ]; then
  dir="$proj/specs/$slug/status"
else
  dir="$proj/.claude/logs"
  slug="${slug:-_unknown}"
fi
mkdir -p "$dir" 2>/dev/null || exit 0
logfile="$dir/activity.jsonl"

ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# Build the record. Summary picks the most useful single field WITHOUT dumping
# file contents (Write/Edit `.content` is excluded).
record=$(printf '%s' "$input" | jq -c --arg ts "$ts" --arg slug "$slug" '
  {
    ts: $ts,
    event: (.hook_event_name // "PreToolUse"),
    session: (.session_id // ""),
    agent_type: (.agent_type // null),
    tool: (.tool_name // ""),
    summary: (
      ( .tool_input.command
        // .tool_input.file_path
        // .tool_input.path
        // .tool_input.url
        // .tool_input.pattern
        // (if (.tool_name // "" | test("Task|Agent"))
              then ((.tool_input.subagent_type // "") + ": " + (.tool_input.description // ""))
              else null end)
        // "" ) | tostring | .[0:300]
    ),
    slug: $slug
  }' 2>/dev/null) || exit 0

[ -n "$record" ] && printf '%s\n' "$record" >> "$logfile" 2>/dev/null

exit 0
