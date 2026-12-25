#!/usr/bin/env bash
set -euo pipefail
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cat > "$dir/manifest.json" <<'JSON'
[{"attachments": [
  {"exportedFileName": "a.png", "suggestedHumanReadableName": "launch_0_1B5FEBDC-CE07-4EAA-9AF7-B8FA2F8A3A03.png", "timestamp": 1},
  {"exportedFileName": "b.png", "suggestedHumanReadableName": "Launch_0_2B5FEBDC-CE07-4EAA-9AF7-B8FA2F8A3A03.png", "timestamp": 2},
  {"exportedFileName": "c.png", "suggestedHumanReadableName": "clip-3_0_3B5FEBDC-CE07-4EAA-9AF7-B8FA2F8A3A03.20", "timestamp": 3},
  {"exportedFileName": "d.png", "suggestedHumanReadableName": "../a b_0_4B5FEBDC-CE07-4EAA-9AF7-B8FA2F8A3A03.png", "timestamp": 4}
]}]
JSON
touch "$dir"/{a,b,c,d}.png
python3 "$(dirname "$0")/rename-screenshots.py" "$dir"
got=$(cd "$dir" && LC_ALL=C ls *.png | tr '\n' ' ')
want="Launch-2.png a-b.png clip-3.20.png launch.png "
[ "$got" = "$want" ] || { echo "got: $got" >&2; exit 1; }
echo ok
