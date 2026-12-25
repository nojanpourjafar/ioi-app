#!/usr/bin/env bash
# Runs xcodebuild. If it fails, the errors and failed tests go in the job summary.
set -uo pipefail
log=$(mktemp)
xcodebuild "$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
if [ "$status" -ne 0 ]; then
  found=$(grep -E "(^|[ :])(error|fatal error): |Test Case '.*' failed \(|exceeded execution time allowance|Restarting after unexpected exit" "$log" |
    sed "s|$PWD/||g" | awk '!seen[$0]++' | head -n 60)
  {
    echo "### xcodebuild failed (exit $status)"
    echo '````'
    if [ -n "$found" ]; then echo "$found"; else tail -n 30 "$log"; fi
    echo '````'
  } >> "${GITHUB_STEP_SUMMARY:-/dev/stderr}"
fi
exit "$status"
