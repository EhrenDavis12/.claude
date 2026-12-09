#!/usr/bin/env bash
# Kills vitest / jest worker processes whose parent test runner is gone.
#
# Why: when a test run is killed mid-file (a Bash timeout, Ctrl-C, a session closing), the
# runner dies but a worker stuck in a busy loop never sees the disconnect. It is re-parented
# to launchd (PPID 1) and keeps spinning a core and growing toward its heap cap. On
# 2026-10-30 seven of them held ~22 GB; on 2026-12-03 four held ~2.4 GB at ~65% CPU each.
#
# A worker with PPID 1 has no runner to report to, so killing it loses nothing. Live workers
# (another session's run in progress) still have their runner as parent and are left alone.
#
# Runs from Claude Code hooks (SessionStart, PostToolUse on Bash, Stop, SubagentStop).
# Silent unless it kills something. Never fails the hook.

set -u

pattern='vitest/dist/workers/|jest-worker/build/workers/|tinypool/dist/entry/'

killed=()
while read -r pid ppid args; do
  [ "$ppid" = "1" ] || continue
  case "${args%% *}" in */node|node) ;; *) continue ;; esac
  if printf '%s' "$args" | grep -Eq "$pattern"; then
    kill "$pid" 2>/dev/null && killed+=("$pid")
  fi
done < <(ps -Ao pid=,ppid=,args= 2>/dev/null)

if [ ${#killed[@]} -gt 0 ]; then
  sleep 1
  for pid in "${killed[@]}"; do kill -9 "$pid" 2>/dev/null || true; done
  log="${CLAUDE_PROJECT_DIR:-.}/.claude/metrics/reaped-test-workers.log"
  mkdir -p "$(dirname "$log")" 2>/dev/null
  printf '%s reaped %s\n' "$(date '+%Y-%m-%dT%H:%M:%S')" "${killed[*]}" >> "$log" 2>/dev/null
  echo "Killed ${#killed[@]} orphaned test worker(s): ${killed[*]}" >&2
fi

exit 0
