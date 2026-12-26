#!/usr/bin/env bash
# Starts the local Supabase stack, three tries: the image registry's rate limit and a busy port are chance.
# A broken migration fails all three, so this hides nothing.
set -uo pipefail
for try in 1 2 3; do
  supabase start && exit 0
  [ "$try" != 3 ] || break
  echo "::warning::supabase start failed (try $try of 3), trying again"
  supabase stop --no-backup || true
  sleep $((try * 30))
  # The last try asks the other registry, in case the usual one is what is failing.
  [ "$try" != 2 ] || export SUPABASE_INTERNAL_IMAGE_REGISTRY=ghcr.io
done
echo "::error::supabase start failed 3 times, see this step's log for the first failure"
exit 1
