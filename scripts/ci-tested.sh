#!/usr/bin/env bash
# Sets the step output "done" if the App workflow already passed on this very commit, as it has when next
# is fast-forwarded into main. Never fails: in any doubt the tests run again.
# Needs GH_TOKEN, GITHUB_REPOSITORY, GITHUB_SHA and GITHUB_OUTPUT.
set -uo pipefail
# Not pull_request runs: those test a merge with main, and a fork's can change the workflow.
url=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/app.yml/runs?head_sha=$GITHUB_SHA&status=success&per_page=100" |
  python3 -c '
import json, os, sys
env = os.environ
for r in json.load(sys.stdin)["workflow_runs"]:
    if (r["head_sha"] == env["GITHUB_SHA"] and r["conclusion"] == "success"
            and r["event"] in ("push", "workflow_dispatch")
            and r["head_repository"]["full_name"] == env["GITHUB_REPOSITORY"]):
        print(r["html_url"])
        break
') || url=
if [ -n "$url" ]; then
  echo "done=true" >> "$GITHUB_OUTPUT"
  echo "::notice title=Not tested again::this commit already passed in $url"
fi
