#!/usr/bin/env bash
set -uo pipefail
. "$(dirname "$0")/lib.sh"

has() { grep -qF -- "$2" "$1"; }
lacks() { ! grep -qF -- "$2" "$1"; }

t_plan_with_changes() {
  setup_env; drive plan; [ $? = 0 ] || return 1
  [ "$(out totals)" = "+1 ~1 -0" ] && [ "$(out has-changes)" = true ] && [ "$(out creates)" = 1 ] || return 1
  has "$GITHUB_STEP_SUMMARY" '### Spica plan' && has "$GITHUB_STEP_SUMMARY" '+ a  one' && lacks "$GITHUB_STEP_SUMMARY" $'\e' || return 1
  has "$FAKE_OUT/comment-created.md" '<!-- spica-ci-action:spica/plan -->' || return 1
  has "$FAKE_OUT/statuses.log" 'state=pending' && has "$FAKE_OUT/statuses.log" 'state=success' && has "$FAKE_OUT/statuses.log" 'description=+1 ~1 -0' && has "$FAKE_OUT/statuses.log" '/statuses/headsha' || return 1
}

t_path_defaults_to_working_directory() {
  setup_env; drive plan
  grep -qF 'args=plan . --' "$FAKE_LOG"
}

t_path_is_passed_and_names_the_report() {
  local command
  for command in plan apply; do
    setup_env; mkdir -p apps/api/spica
    SPICA_ACTION_PATH=./apps/api/spica/ drive "$command" || return 1
    has "$FAKE_LOG" "args=$command ./apps/api/spica/ --" || return 1
    has "$FAKE_OUT/statuses.log" "context=spica/$command/apps/api/spica" || return 1
    has "$FAKE_OUT/comment-created.md" "<!-- spica-ci-action:spica/$command/apps/api/spica -->" || return 1
  done
}

t_missing_path_fails_before_the_cli_runs() {
  setup_env; SPICA_ACTION_PATH=nope drive apply >/dev/null; [ $? = 90 ] && [ ! -s "$FAKE_LOG" ]
}

t_skip_secret_values_off_by_default() {
  setup_env; drive plan
  lacks "$FAKE_LOG" '--skip-secret-values'
}

t_skip_secret_values_on_plan() {
  setup_env; SPICA_ACTION_SKIP_SECRET_VALUES=true drive plan; [ $? = 0 ] || return 1
  has "$FAKE_LOG" '--skip-secret-values'
}

t_skip_secret_values_ignored_on_apply() {
  setup_env; SPICA_ACTION_SKIP_SECRET_VALUES=true drive apply; [ $? = 0 ] || return 1
  lacks "$FAKE_LOG" '--skip-secret-values'
}

t_concurrency_left_to_the_cli_by_default() {
  local command
  for command in plan apply; do
    setup_env; drive "$command"
    lacks "$FAKE_LOG" '--concurrency' || return 1
  done
}

t_concurrency_is_passed() {
  local command
  for command in plan apply; do
    setup_env; SPICA_ACTION_CONCURRENCY=1 drive "$command" || return 1
    has "$FAKE_LOG" '--concurrency 1' || return 1
  done
}

t_abort_on_error_by_default() {
  setup_env; drive apply; [ $? = 0 ] || return 1
  has "$FAKE_LOG" '--abort-on-error'
}

t_abort_on_error_can_be_turned_off() {
  setup_env; SPICA_ACTION_ABORT_ON_ERROR=false FAKE_APPLY=fail drive apply; [ $? = 1 ] || return 1
  lacks "$FAKE_LOG" '--abort-on-error'
}

t_locked_version_is_installed_from_the_lockfile() {
  setup_env; drive plan >"$FAKE_OUT/stdout"; [ $? = 0 ] || return 1
  has "$HOME/npm.log" 'args=ci ' && has "$HOME/npm.log" '--ignore-scripts' && lacks "$FAKE_OUT/stdout" 'no lockfile'
}

t_other_version_is_installed_without_scripts() {
  setup_env; SPICA_ACTION_CLI_VERSION=9.9.9 drive plan >"$FAKE_OUT/stdout"; [ $? = 0 ] || return 1
  has "$HOME/npm.log" 'args=install ' && has "$HOME/npm.log" '--ignore-scripts' && has "$HOME/npm.log" '@spica/cli@9.9.9' && has "$FAKE_OUT/stdout" 'no lockfile'
}

t_install_does_not_get_the_job_environment() {
  setup_env; GITHUB_TOKEN=ghtoken SPICA_VALUE_X=hello OTHER_SECRET=other drive plan; [ $? = 0 ] || return 1
  has "$HOME/npm.log" 'PATH=' && lacks "$HOME/npm.log" 'secretkey123' && lacks "$HOME/npm.log" 'hello' && lacks "$HOME/npm.log" 'ghtoken' && lacks "$HOME/npm.log" 'OTHER_SECRET'
}

t_npm_settings_reach_the_install() {
  setup_env; npm_config_registry=https://registry.test/ HTTPS_PROXY=http://proxy.test drive plan; [ $? = 0 ] || return 1
  has "$HOME/npm.log" 'npm_config_registry=https://registry.test/' && has "$HOME/npm.log" 'HTTPS_PROXY=http://proxy.test'
}

t_default_cli_version_is_the_locked_one() {
  local default
  default=$(sed -n '/^  cli-version:/,/default:/s/.*default: "\(.*\)"/\1/p' "$root/action.yml")
  [ -n "$default" ] || return 1
  [ "$default" = "$(node -p 'require(process.argv[1]).dependencies["@spica/cli"]' "$root/cli/package.json")" ] &&
    [ "$default" = "$(node -p 'require(process.argv[1]).packages["node_modules/@spica/cli"].version' "$root/cli/package-lock.json")" ]
}

t_fence_longer_than_content() {
  setup_env; drive plan
  has "$GITHUB_STEP_SUMMARY" '````diff'
}

t_plan_without_changes() {
  setup_env; FAKE_PLAN=none drive plan; [ $? = 0 ] || return 1
  [ "$(out has-changes)" = false ] && [ "$(out totals)" = "+0 ~0 -0" ] || return 1
  has "$GITHUB_STEP_SUMMARY" 'No changes. Local state matches remote.' && [ "$(grep -c 'args=plan' "$FAKE_LOG")" = 1 ]
}

t_plan_failure() {
  setup_env; FAKE_PLAN=fail drive plan; [ $? = 1 ] || return 1
  has "$GITHUB_STEP_SUMMARY" '### Spica plan failed' && has "$GITHUB_STEP_SUMMARY" 'sufficient permissions' || return 1
  has "$FAKE_OUT/comment-created.md" 'sufficient permissions' && has "$FAKE_OUT/statuses.log" 'state=failure' && has "$FAKE_OUT/statuses.log" 'Plan failed'
}

t_apply_success() {
  setup_env; drive apply; [ $? = 0 ] || return 1
  has "$GITHUB_STEP_SUMMARY" '### Spica apply' && has "$GITHUB_STEP_SUMMARY" 'Apply completed' && lacks "$GITHUB_STEP_SUMMARY" $'\e' || return 1
  lacks "$FAKE_LOG" 'args=plan' && [ "$(out totals)" = "+1 ~1 -0" ] && [ "$(out has-changes)" = true ] || return 1
  has "$FAKE_OUT/statuses.log" 'context=spica/apply' && has "$FAKE_OUT/statuses.log" 'description=Applied'
}

t_apply_failure() {
  setup_env; FAKE_APPLY=fail drive apply; [ $? = 1 ] || return 1
  has "$GITHUB_STEP_SUMMARY" 'Completed with 1 failure' && has "$GITHUB_STEP_SUMMARY" 'boom' && has "$FAKE_OUT/comment-created.md" 'boom' && has "$FAKE_OUT/statuses.log" 'Apply failed'
}

t_apply_without_report() {
  setup_env; FAKE_APPLY=crash drive apply; [ $? = 1 ] || return 1
  has "$GITHUB_STEP_SUMMARY" '### Spica apply failed' && has "$GITHUB_STEP_SUMMARY" 'connection refused' && has "$FAKE_OUT/statuses.log" 'Apply failed'
}

t_api_key_goes_through_the_environment() {
  setup_env; drive plan
  has "$FAKE_LOG" 'apikey_env=secretkey123 value=unset args=context set --name ci --url https://spica.test/api' || return 1
  lacks "$FAKE_LOG" '--apikey' || return 1
  [ "$(grep -c 'apikey_env=unset' "$FAKE_LOG")" = 2 ] && lacks "$FAKE_LOG" 'apikey_env=secretkey123 value=unset args=plan'
}

t_comment_updated_when_marker_exists() {
  setup_env; FAKE_EXISTING=99 drive plan
  [ -f "$FAKE_OUT/comment-patched.md" ] && [ ! -f "$FAKE_OUT/comment-created.md" ] && has "$FAKE_OUT/gh.log" 'comments/99'
}

t_comment_truncated_within_limit() {
  setup_env; FAKE_LINES=20000 drive plan
  local chars; chars=$(LC_ALL=en_US.UTF-8 wc -m <"$FAKE_OUT/comment-created.md" 2>/dev/null || wc -c <"$FAKE_OUT/comment-created.md")
  [ "$chars" -lt 65536 ] && has "$FAKE_OUT/comment-created.md" 'truncated' && [ "$(grep -c '^````$' "$FAKE_OUT/comment-created.md")" = 1 ] && has "$GITHUB_STEP_SUMMARY" '+line' && lacks "$GITHUB_STEP_SUMMARY" 'truncated'
}

t_comment_disabled_and_status_disabled() {
  setup_env; export SPICA_ACTION_STATUS_NAME=""; COMMENT=false drive plan
  [ ! -e "$FAKE_OUT/gh.log" ]
}

t_status_failure_does_not_fail_run() {
  setup_env; FAKE_STATUS_FAIL=1 drive plan; [ $? = 0 ]
}

t_isolation_and_cleanup() {
  setup_env; drive plan
  [ ! -e "$HOME/.spicactx" ] || return 1
  has "$FAKE_LOG" "home=$RUNNER_TEMP/spica-ci-action." && lacks "$FAKE_LOG" "home=$HOME " || return 1
  lacks "$FAKE_LOG" 'gh_token=ghtoken' || return 1
  [ -z "$(ls -A "$RUNNER_TEMP")" ] && ! grep -rq secretkey123 "$RUNNER_TEMP" "$GITHUB_STEP_SUMMARY" "$FAKE_OUT"
}

t_cleanup_after_failure() {
  setup_env; FAKE_PLAN=fail drive plan; [ -z "$(ls -A "$RUNNER_TEMP")" ]
}

kill_tree() {
  local child
  for child in $(pgrep -P "$1"); do kill_tree "$child"; done
  kill -TERM "$1" 2>/dev/null
}

t_home_removed_when_terminated() {
  setup_env
  export SPICA_ACTION_COMMAND=plan; "$root/scripts/prepare.sh"
  export SPICA_ACTION_WORK_DIR="$(out work-dir)" SPICA_ACTION_REPORT_ID=x
  FAKE_SLEEP=30 "$root/scripts/run.sh" & local pid=$!
  for _ in $(seq 1 50); do [ -e "$SPICA_ACTION_WORK_DIR/home/.spicactx" ] && break; sleep 0.1; done
  [ -e "$SPICA_ACTION_WORK_DIR/home/.spicactx" ] || return 1
  kill_tree "$pid"; wait "$pid" 2>/dev/null
  [ ! -e "$SPICA_ACTION_WORK_DIR/home" ]
}

t_skip_on_fork_without_secrets() {
  setup_env; export SPICA_URL="" SPICA_APIKEY=""
  echo '{"pull_request":{"number":3,"head":{"sha":"x","repo":{"fork":true}}}}' >"$GITHUB_EVENT_PATH"
  drive plan; [ $? = 0 ] && has "$GITHUB_STEP_SUMMARY" 'Skipped' && [ ! -s "$FAKE_LOG" ] && [ ! -e "$FAKE_OUT/gh.log" ]
}

t_skip_on_dependabot_without_secrets() {
  setup_env; export SPICA_URL="" SPICA_APIKEY="" GITHUB_ACTOR="dependabot[bot]"
  drive plan; [ $? = 0 ] && has "$GITHUB_STEP_SUMMARY" 'Dependabot secrets' && [ ! -s "$FAKE_LOG" ]
}

t_dependabot_runs_when_secrets_are_set() {
  setup_env; export GITHUB_ACTOR="dependabot[bot]"
  drive plan; [ $? = 0 ] && [ "$(out totals)" = "+1 ~1 -0" ]
}

t_fails_without_secrets_on_same_repo() {
  setup_env; export SPICA_URL=""; drive plan; [ $? = 90 ]
}

t_rejects_spicarc() {
  setup_env; echo '{}' >.spicarc; drive plan; [ $? = 90 ]
}

t_rejects_unknown_command() {
  setup_env; drive destroy; [ $? = 90 ]
}

t_spica_values_pass_through() {
  setup_env; SPICA_VALUE_X=hello drive plan; has "$FAKE_LOG" 'value=hello'
}

for t in $(declare -F | awk '/ t_/ {print $3}'); do check "$t" "$t"; done
[ "$failures" = 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
