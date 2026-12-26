#!/usr/bin/env bash
# Checks the small CI scripts against stand-in tools.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cd "$tmp"
fake() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
export PATH="$tmp/bin:$PATH" GITHUB_OUTPUT="$tmp/output"
die() { echo "$1"; cat "$tmp/out" 2>/dev/null; exit 1; }

# ci-screenshots.sh: the stand-in exports one attachment unless the bundle is called "empty".
fake xcrun 'while [ $# -gt 1 ]; do [ "$1" != --path ] || bundle=$2; [ "$1" != --output-path ] || out=$2; shift; done
[ "$bundle" != broken ] || exit 64
mkdir -p "$out"
if [ "$bundle" = empty ]; then echo "[]" > "$out/manifest.json"; exit 0; fi
touch "$out/raw.png"
echo "[{\"attachments\":[{\"exportedFileName\":\"raw.png\",\"suggestedHumanReadableName\":\"home.png\"}]}]" > "$out/manifest.json"'
shots() { # bundle, outcome, wanted status, wanted output
  rm -rf screenshots output; : > output
  got=0
  bash "$here/ci-screenshots.sh" "$1" "$2" > out 2>&1 || got=$?
  [ "$got" = "$3" ] || die "screenshots $1 $2: exit $got, wanted $3"
  [ "$(cat output)" = "$4" ] || die "screenshots $1 $2: output '$(cat output)', wanted '$4'"
}
touch good empty broken
shots good success 0 found=true
[ -f screenshots/home.png ] || die "not renamed"
shots good failure 0 found=true
shots missing failure 0 ""
shots broken failure 0 ""
shots empty failure 0 ""
shots empty success 1 ""
shots missing success 1 ""
# ci-tested.sh: only a passing run of this commit, by this repository itself, counts.
run() { # sha, conclusion, event, repository
  echo "{\"head_sha\":\"$1\",\"conclusion\":\"$2\",\"event\":\"$3\",\"head_repository\":{\"full_name\":\"$4\"},\"html_url\":\"u\"}"
}
fake gh '[ -f runs ] || exit 1; cat runs'
tested() { # wanted output, runs...
  local want=$1; shift
  : > output
  if [ $# = 0 ]; then rm -f runs; else (IFS=,; echo "{\"workflow_runs\":[$*]}") > runs; fi
  GH_TOKEN=x GITHUB_REPOSITORY=o/r GITHUB_SHA=abc bash "$here/ci-tested.sh" > out 2>&1 || die "tested: failed"
  [ "$(cat output)" = "$want" ] || die "tested $*: output '$(cat output)', wanted '$want'"
}
tested done=true "$(run abc success workflow_dispatch o/r)"
tested done=true "$(run abc failure push o/r)" "$(run abc success push o/r)"
tested "" "$(run abc success pull_request o/r)" "$(run abc success push fork/r)" \
  "$(run def success push o/r)" "$(run abc cancelled push o/r)"
tested ""
# ci-boot.sh: the stand-in refuses to boot the first $FAILS times.
fake sleep ':'
fake jq 'cat > /dev/null; [ "$7" = Phone ] && echo U1'
fake xcrun 'case $2 in
  list) echo "{\"devices\":{\"com.apple.CoreSimulator.SimRuntime.R\":[{\"name\":\"Phone\",\"udid\":\"U1\"}]}}" ;;
  boot) echo . >> boots; [ "$(wc -l < boots)" -gt "$FAILS" ] ;;
esac'
boot() { # name, failures, wanted status, wanted boots
  : > boots; : > env
  got=0
  FAILS=$2 GITHUB_ENV=env bash "$here/ci-boot.sh" R "$1" > out 2>&1 || got=$?
  [ "$got" = "$3" ] && [ "$(wc -l < boots | tr -d ' ')" = "$4" ] || die "boot $1 failing $2 times: exit $got"
}
boot Phone 0 0 1
boot Phone 2 0 3
grep -qx SIM=U1 env || die "no simulator id"
boot Phone 3 1 3
boot Tablet 0 1 0
# ci-db-start.sh: the stand-in fails to start the first $FAILS times.
fake supabase 'case $1 in
  start) echo "${SUPABASE_INTERNAL_IMAGE_REGISTRY:-usual}" >> starts; [ "$(wc -l < starts)" -gt "$FAILS" ] ;;
  stop) echo stop >> stops ;;
esac'
db() { # failures, wanted status, wanted registries
  : > starts; : > stops
  got=0
  FAILS=$1 bash "$here/ci-db-start.sh" > out 2>&1 || got=$?
  [ "$got" = "$2" ] && [ "$(echo $(cat starts))" = "$3" ] || die "database failing $1 times: exit $got, $(cat starts)"
}
unset SUPABASE_INTERNAL_IMAGE_REGISTRY
db 0 0 usual
db 1 0 "usual usual"
db 2 0 "usual usual ghcr.io"
db 3 1 "usual usual ghcr.io"
[ "$(wc -l < stops | tr -d ' ')" = 2 ] || die "a half-started stack was left up"
echo ok
