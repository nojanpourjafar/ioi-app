#!/usr/bin/env bash
# Takes the screenshots out of a test run and sets the step output "found" if there are any.
# After a failed run it takes what there is and never fails itself, so the only red mark is the real one.
# Usage: ci-screenshots.sh RESULT_BUNDLE TEST_STEP_OUTCOME
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [ -e "$1" ]; then
  xcrun xcresulttool export attachments --path "$1" --output-path screenshots &&
    python3 "$here/rename-screenshots.py" screenshots
fi
if ls screenshots/*.png; then
  echo "found=true" >> "$GITHUB_OUTPUT"
elif [ "$2" = success ]; then
  echo "::error::the tests passed but left no screenshots in $1"
  exit 1
else
  echo "no screenshots: the failed test step says why"
fi
