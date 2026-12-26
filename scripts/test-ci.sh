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
echo ok
