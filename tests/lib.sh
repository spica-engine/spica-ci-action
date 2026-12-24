# shellcheck shell=bash
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failures=0

setup_env() {
  t=$(mktemp -d)
  export FAKE_OUT="$t/out" FAKE_LOG="$t/spica.log" RUNNER_TEMP="$t/runner" HOME="$t/realhome"
  mkdir -p "$FAKE_OUT" "$RUNNER_TEMP" "$HOME" "$t/project"
  : >"$FAKE_LOG"
  export GITHUB_OUTPUT="$t/output" GITHUB_STEP_SUMMARY="$t/summary" GITHUB_EVENT_PATH="$t/event.json"
  : >"$GITHUB_OUTPUT"; : >"$GITHUB_STEP_SUMMARY"
  export GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=7 GITHUB_SERVER_URL=https://github.com GITHUB_SHA=mergesha GITHUB_ACTOR=someone
  echo '{"pull_request":{"number":12,"head":{"sha":"headsha","repo":{"fork":false}}}}' >"$GITHUB_EVENT_PATH"
  export PATH="$root/tests/cli:$root/tests/gh:$PATH"
  export SPICA_URL=https://spica.test/api SPICA_APIKEY=secretkey123 SPICA_ACTION_CLI_VERSION=0.25.1
  export SPICA_ACTION_STATUS_NAME=auto GH_TOKEN=ghtoken
  unset SPICA_ACTION_PATH SPICA_ACTION_SKIP_SECRET_VALUES SPICA_ACTION_CONCURRENCY SPICA_ACTION_ABORT_ON_ERROR FAKE_SLEEP FAKE_PLAN FAKE_APPLY FAKE_LINES FAKE_EXISTING FAKE_STATUS_FAIL
  cd "$t/project"
}

out() { grep -E "^$1=" "$GITHUB_OUTPUT" | tail -1 | cut -d= -f2-; }

# Mirrors the step order and the conditions of action.yml.
drive() {
  export SPICA_ACTION_COMMAND="$1" run_exit=0
  local comment="${COMMENT:-true}" s="$root/scripts"
  "$s/prepare.sh" || return 90
  [ "$(out skip)" = true ] && return 0
  export SPICA_ACTION_SHA="$(out sha)" SPICA_ACTION_PR="$(out pr)" SPICA_ACTION_WORK_DIR="$(out work-dir)"
  export SPICA_ACTION_REPORT_ID="$(out report-id)"
  SPICA_ACTION_STATUS_NAME="$(out status-name)"; export SPICA_ACTION_STATUS_NAME
  [ -n "$SPICA_ACTION_STATUS_NAME" ] && "$s/status.sh" pending Working
  (env -u GH_TOKEN "$s/run.sh") || run_exit=$?
  if [ "$comment" = true ] && [ -n "$SPICA_ACTION_PR" ]; then "$s/comment.sh"; fi
  if [ -n "$SPICA_ACTION_STATUS_NAME" ]; then
    SPICA_ACTION_OUTCOME=$([ "$run_exit" = 0 ] && echo success || echo failure) \
      SPICA_ACTION_TOTALS="$(out totals)" "$s/final-status.sh"
  fi
  "$s/cleanup.sh"
  return "$run_exit"
}

check() {
  local name="$1"; shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; failures=$((failures + 1)); fi
}
