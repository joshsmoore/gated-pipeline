#!/usr/bin/env bash
# Stop + SubagentStop hook — regenerate the active feature's status report
# (specs/<slug>/status/status.html + status.json) from the workflow artifacts
# and the activity log.
#
# Fires once per assistant turn (Stop) and once per subagent finish
# (SubagentStop) — NOT per tool call — so the cost is small. Never blocks the
# session; all output/errors are discarded.

set -uo pipefail

input=$(cat 2>/dev/null || true)   # the hook's stdin payload; only .cwd is used

proj="${CLAUDE_PROJECT_DIR:-$PWD}"
root="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
# Only projects that opted in with a pipeline profile get a status report.
[ -f "$proj/.claude/pipeline.md" ] || exit 0
command -v ruby >/dev/null 2>&1 || exit 0

# GitHub PR/issue state is cached in status.json for 10 min (see fetch_github),
# so the per-turn gh lookup is paid at most once per window, not every turn.
# Run from the session's own directory: claude-status reads the checkout that
# holds the feature, the current directory (a feature worktree) first.
cwd=""
command -v jq >/dev/null 2>&1 && cwd=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null || true)
[ -n "$cwd" ] && [ -d "$cwd" ] && cd "$cwd" 2>/dev/null
ruby "$root/bin/claude-status" --write >/dev/null 2>&1 || true

exit 0
