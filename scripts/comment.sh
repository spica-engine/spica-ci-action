#!/usr/bin/env bash
set -uo pipefail
. "$(dirname "$0")/lib.sh"

body="$SPICA_ACTION_WORK_DIR/comment.md"
[ -f "$body" ] || exit 0

repo="${GITHUB_REPOSITORY}"
marker="<!-- spica-ci-action:${SPICA_ACTION_REPORT_ID} -->"

existing=$(gh api "repos/${repo}/issues/${SPICA_ACTION_PR}/comments" --paginate \
  --jq ".[] | select(.body | contains(\"${marker}\")) | .id" | head -n 1) || {
  warn "Could not list pull request comments."
  exit 0
}

if [ -n "$existing" ]; then
  gh api --method PATCH "repos/${repo}/issues/comments/${existing}" -F body=@"$body" >/dev/null
else
  gh api --method POST "repos/${repo}/issues/${SPICA_ACTION_PR}/comments" -F body=@"$body" >/dev/null
fi || warn "Could not write the pull request comment."
exit 0
