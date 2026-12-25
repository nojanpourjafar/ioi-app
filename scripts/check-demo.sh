#!/usr/bin/env bash
# Looks for the made-up demo people in a built app.
#   check-demo.sh <path> absent    a build with a server: none of them may be in it
#   check-demo.sh <path> present   a demo build: they are, so "absent" is a real check
set -euo pipefail
app=${1:?path to the built app}
[ -d "$app" ] || { echo "error: no app at $app" >&2; exit 1; }

found() { grep -rlaF -- "$1" "$app"; }
case ${2:-} in
  absent)
    for text in alex@example.com taylor@example.com casey@example.com; do
      if found "$text"; then echo "error: demo data in a build with a server: $text" >&2; exit 1; fi
    done ;;
  present)
    # Not alex@: the demo world puts that one together while running.
    for text in taylor@example.com casey@example.com; do
      found "$text" > /dev/null || { echo "error: no demo data in a demo build: $text" >&2; exit 1; }
    done ;;
  *) echo "usage: check-demo.sh <path> absent|present" >&2; exit 2 ;;
esac
echo "demo data $2: ok"
