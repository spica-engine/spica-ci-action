#!/usr/bin/env bash
set -uo pipefail

case "$SPICA_ACTION_OUTCOME" in
  success)
    if [ "$SPICA_ACTION_COMMAND" = plan ]; then
      description="${SPICA_ACTION_TOTALS:-Planned}"
    else
      description="Applied"
    fi
    "$(dirname "$0")/status.sh" success "$description"
    ;;
  cancelled) "$(dirname "$0")/status.sh" failure "Cancelled" ;;
  *) "$(dirname "$0")/status.sh" failure "$([ "$SPICA_ACTION_COMMAND" = plan ] && echo "Plan failed" || echo "Apply failed")" ;;
esac
