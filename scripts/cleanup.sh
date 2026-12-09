#!/usr/bin/env bash
set -euo pipefail

case "$SPICA_ACTION_WORK_DIR" in
  */spica-ci-action.*) rm -rf "$SPICA_ACTION_WORK_DIR" ;;
  *)
    echo "::warning::Refusing to remove unexpected directory $SPICA_ACTION_WORK_DIR"
    ;;
esac
