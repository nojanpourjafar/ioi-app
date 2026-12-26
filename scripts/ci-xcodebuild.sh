#!/usr/bin/env bash
# Runs xcodebuild. If it fails, the errors and failed tests go in the job summary.
set -uo pipefail
log=$(mktemp)
# CI_ARCHS=arm64 for simulator builds on Apple-silicon runners; never set it for a device archive.
# Nobody opens a runner's build in the editor, so it skips the index too.
xcodebuild "$@" ${CI_ARCHS:+"ARCHS=$CI_ARCHS" COMPILER_INDEX_STORE_ENABLE=NO} \
  ${CI_PACKAGES:+-clonedSourcePackagesDirPath "$CI_PACKAGES"} 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
# xcodebuild passes when the tests asked for are compiled out or skipped, so a test run must pass at least one.
if [ "$status" -eq 0 ] && [[ " $* " == *" test "* || " $* " == *" test-without-building "* ]] &&
  ! grep -qE "Test [Cc]ase .* passed" "$log"; then
  echo "error: xcodebuild succeeded but no test passed: nothing was checked" | tee -a "$log"
  status=1
fi
if [ "$status" -ne 0 ]; then
  all=$(grep -E "(^|[ :])(error|fatal error): |Test Case '.*' failed \(|exceeded execution time allowance|Restarting after unexpected exit" "$log" |
    sed "s|$PWD/||g" | awk '!seen[$0]++')
  # A passing accessibility audit prints "error: audit on" lines too: keep them below the real failures.
  found=$({ grep -v '^error: audit on ' <<< "$all"; grep '^error: audit on ' <<< "$all"; } | head -n 60)
  # The run's front page shows this, instead of only the exit code.
  first=$(head -n 1 <<< "$found")
  [ -z "$first" ] || echo "::error title=xcodebuild failed::${first//%/%25}"
  {
    echo "### xcodebuild failed (exit $status)"
    echo '````'
    if [ -n "$found" ]; then echo "$found"; else tail -n 30 "$log"; fi
    echo '````'
  } >> "${GITHUB_STEP_SUMMARY:-/dev/stderr}"
fi
if [ "$status" -eq 0 ]; then
  # A retry that passed still means a test failed once: say so.
  flaky=$(grep -E "Test Case '.*' failed \(" "$log" | awk '!seen[$0]++')
  if [ -n "$flaky" ]; then
    echo "::warning::some tests passed only on a retry, see the run summary"
    printf '### Passed only on a retry\n````\n%s\n````\n' "$flaky" >> "${GITHUB_STEP_SUMMARY:-/dev/stderr}"
  fi
fi
exit "$status"
