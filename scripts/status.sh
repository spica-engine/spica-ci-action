#!/usr/bin/env bash
set -uo pipefail
. "$(dirname "$0")/lib.sh"

state="$1"
description="$2"

gh api "repos/${GITHUB_REPOSITORY}/statuses/${SPICA_ACTION_SHA}" \
  -f state="$state" \
  -f context="$SPICA_ACTION_STATUS_NAME" \
  -f description="${description:0:140}" \
  -f target_url="${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}" >/dev/null ||
  warn "Could not set the $state commit status."
exit 0
