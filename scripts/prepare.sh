#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/lib.sh"

case "$SPICA_ACTION_COMMAND" in
  plan | apply) ;;
  *)
    echo "::error::command must be plan or apply, got '$SPICA_ACTION_COMMAND'"
    exit 1
    ;;
esac

default_name="spica/$SPICA_ACTION_COMMAND"
path="${SPICA_ACTION_PATH-}"
path="${path#./}"
path="${path%/}"
[ -n "$path" ] && [ "$path" != . ] && default_name="$default_name/$path"

status_name="$SPICA_ACTION_STATUS_NAME"
[ "$status_name" = auto ] && status_name="$default_name"
report_id="${status_name:-$default_name}"

{
  echo "status-name=$status_name"
  echo "report-id=$report_id"
  echo "sha=$(event_value "e.pull_request?.head?.sha ?? process.env.GITHUB_SHA")"
  echo "pr=$(event_value "e.pull_request?.number")"
} >>"$GITHUB_OUTPUT"

if [ -z "${SPICA_URL-}" ] || [ -z "${SPICA_APIKEY-}" ]; then
  if [ "$(event_value "e.pull_request?.head?.repo?.fork")" = true ] || [ "${GITHUB_ACTOR-}" = "dependabot[bot]" ]; then
    message="Skipped spica $SPICA_ACTION_COMMAND: this pull request has no access to the repository secrets. For Dependabot pull requests, add the same secrets under Dependabot secrets."
    echo "::notice::$message"
    echo "$message" >>"$GITHUB_STEP_SUMMARY"
    echo "skip=true" >>"$GITHUB_OUTPUT"
    exit 0
  fi
  echo "::error::SPICA_URL and SPICA_APIKEY are required. Set them with env: on the step or the job."
  exit 1
fi

# The CLI reads a missing folder as an empty project, so apply would delete every resource.
if [ -n "${SPICA_ACTION_PATH-}" ] && [ ! -d "$SPICA_ACTION_PATH" ]; then
  echo "::error::path '$SPICA_ACTION_PATH' is not a directory."
  exit 1
fi

if compgen -G '.spicarc*' >/dev/null; then
  echo "::error::A .spicarc file in the working directory would be rewritten by 'spica context switch'. Remove it or run the action from another directory."
  exit 1
fi

work_dir=$(mktemp -d "${RUNNER_TEMP:-/tmp}/spica-ci-action.XXXXXX")
chmod 700 "$work_dir"
echo "work-dir=$work_dir" >>"$GITHUB_OUTPUT"
