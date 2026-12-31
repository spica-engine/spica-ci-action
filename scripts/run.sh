#!/usr/bin/env bash
set -uo pipefail
. "$(dirname "$0")/lib.sh"

work="$SPICA_ACTION_WORK_DIR"
home="$work/home"
prefix="$work/cli"
bin="$prefix/node_modules/.bin/spica"
log="$work/output.log"
locked="$(cd "$(dirname "$0")/../cli" && pwd)"
detail="$work/detail.md"
mkdir -p "$home" "$prefix"
chmod 700 "$home"
: >"$log"

trap 'rm -rf "$home"' EXIT
trap 'exit 143' TERM INT

COMMENT_LIMIT=60000
SUMMARY_LIMIT=900000

# A private HOME keeps the context file away from other jobs on the same host.
# The tokens and the API key are removed from the CLI's environment on purpose.
spica() {
  HOME="$home" env -u GITHUB_TOKEN -u GH_TOKEN -u SPICA_APIKEY "$bin" "$@"
}

# The key goes in through the environment, so it never shows up in a process list.
connect() {
  HOME="$home" env -u GITHUB_TOKEN -u GH_TOKEN "$bin" context set --name ci --url "$SPICA_URL"
}

build_report() {
  local limit="$1" note="$2" out="$3" truncated=0
  {
    echo "<!-- spica-ci-action:${SPICA_ACTION_REPORT_ID} -->"
    truncate_markdown "$detail" "$limit" || truncated=1
    if [ "$truncated" = 1 ]; then printf '\n%s\n' "$note"; fi
  } >"$out"
}

publish() {
  build_report "$SUMMARY_LIMIT" "_Output truncated at the job summary size limit._" "$work/summary.md"
  cat "$work/summary.md" >>"$GITHUB_STEP_SUMMARY"
  build_report "$COMMENT_LIMIT" "_Output truncated to fit a comment. The job summary has the full output._" "$work/comment.md"
}

report_failure() {
  local fence
  fence=$(fence_for "$1")
  {
    echo "### Spica ${SPICA_ACTION_COMMAND} failed"
    echo
    echo "$fence"
    cat "$1"
    echo "$fence"
  } >"$detail"
  publish
}

totals_from() {
  local counts creates=0 updates=0 deletes=0
  counts=$(grep -m1 -E '^(\*\*Plan:\*\*|Planned:)' "$1" | grep -oE '[+~-][0-9]+' | tr -d '+~-' | tr '\n' ' ')
  [ -n "$counts" ] && read -r creates updates deletes <<<"$counts"
  {
    echo "totals=+$creates ~$updates -$deletes"
    echo "has-changes=$([ $((creates + updates + deletes)) -gt 0 ] && echo true || echo false)"
    echo "creates=$creates"
    echo "updates=$updates"
    echo "deletes=$deletes"
  } >>"$GITHUB_OUTPUT"
  [ -n "$counts" ]
}

# npm gets only what it needs to reach a registry, not the job's environment with its secrets.
clean_npm() {
  local name keep=("PATH=$PATH" "HOME=${HOME-}")
  for name in TMPDIR HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy \
    NODE_EXTRA_CA_CERTS SSL_CERT_FILE NODE_AUTH_TOKEN $(compgen -e | grep -i '^npm_config_'); do
    [ -n "${!name-}" ] && keep+=("$name=${!name}")
  done
  env -i "${keep[@]}" npm "$@"
}

locked_version() {
  node -p 'require(process.argv[1]).dependencies["@spica/cli"]' "$locked/package.json"
}

# No package may run code while being installed.
install_cli() {
  local options=(--prefix "$prefix" --ignore-scripts --no-audit --no-fund --loglevel=error)
  if [ "$SPICA_ACTION_CLI_VERSION" = "$(locked_version)" ]; then
    cp "$locked/package.json" "$locked/package-lock.json" "$prefix/" && clean_npm ci "${options[@]}"
  else
    clean_npm install "${options[@]}" "@spica/cli@${SPICA_ACTION_CLI_VERSION}"
  fi
}

setup() {
  install_cli &&
    connect &&
    spica context switch ci
}

# The path goes first: the CLI takes an argument that follows --no-color as that flag's value.
run_plan() {
  local exit_code=0 flags=(--detailed --detailed-exitcode --format markdown --no-color)
  [ "${SPICA_ACTION_SKIP_SECRET_VALUES-}" = true ] && flags+=(--skip-secret-values)
  [ -n "${SPICA_ACTION_CONCURRENCY-}" ] && flags+=(--concurrency "$SPICA_ACTION_CONCURRENCY")
  spica plan "${SPICA_ACTION_PATH:-.}" "${flags[@]}" >"$detail" 2>"$log" || exit_code=$?
  if [ "$exit_code" -ne 0 ] && [ "$exit_code" -ne 2 ]; then
    cat "$detail" >>"$log"
    report_failure "$log"
    return "$exit_code"
  fi
  totals_from "$detail" || [ "$exit_code" -eq 0 ] || {
    echo "Could not read the totals from the plan output." >"$log"
    report_failure "$log"
    return 1
  }
  publish
}

run_apply() {
  local exit_code=0 flags=(--detailed --auto-approve --format markdown --no-color)
  [ "${SPICA_ACTION_ABORT_ON_ERROR-}" != false ] && flags+=(--abort-on-error)
  [ -n "${SPICA_ACTION_CONCURRENCY-}" ] && flags+=(--concurrency "$SPICA_ACTION_CONCURRENCY")
  spica apply "${SPICA_ACTION_PATH:-.}" "${flags[@]}" >"$detail" 2>"$log" || exit_code=$?
  if [ ! -s "$detail" ]; then
    report_failure "$log"
    return $((exit_code == 0 ? 1 : exit_code))
  fi
  totals_from "$detail" || true
  publish
  return "$exit_code"
}

if [ "$SPICA_ACTION_CLI_VERSION" != "$(locked_version)" ]; then
  echo "::notice::@spica/cli ${SPICA_ACTION_CLI_VERSION} has no lockfile in this action, so its dependencies resolve at install time."
fi

if ! setup >"$log" 2>&1; then
  report_failure "$log"
  exit 1
fi

"run_${SPICA_ACTION_COMMAND}"
exit $?
