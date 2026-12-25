#!/usr/bin/env bash
# xcodebuild passes when -only-testing names a test that doesn't exist, so every name in the workflows
# must be in the sources.  usage: check-test-names.sh [repo-root]
set -euo pipefail
cd "${1:-$(dirname "$0")/..}"
fail=0

check() { # Target[/Class[/method]]
  local target class method dir
  IFS=/ read -r target class method <<<"$1"
  case $target in
    IOITests) dir=Tests ;;
    IOIUITests) dir=UITests ;;
    IOIWatchUITests) dir=WatchUITests ;;
    *) echo "FAIL: no such test target: $1" >&2; fail=1; return ;;
  esac
  [ -z "$class" ] || grep -rqE "class $class([^A-Za-z0-9_]|$)" "$dir" || { echo "FAIL: no such test class: $1" >&2; fail=1; }
  [ -z "$method" ] || grep -rqE "func $method\(" "$dir" || { echo "FAIL: no such test: $1" >&2; fail=1; }
}

names=$(grep -rhoE -- '-(only|skip)-testing:[A-Za-z0-9_/]+' .github/workflows | cut -d: -f2)
# The iPhone shards are split by a list of method names.
for method in $(sed -n 's/^ *SLOW_TESTS: *//p' .github/workflows/app.yml); do
  names="$names IOIUITests/AppTests/$method"
done
[ -n "$names" ] || { echo "FAIL: found no test names to check" >&2; exit 1; }
for name in $names; do check "${name%/}"; done
[ "$fail" = 0 ] && echo "test names: ok"
exit "$fail"
