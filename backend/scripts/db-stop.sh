#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/pg-env.sh"
if [ -s "$DATA_DIR/PG_VERSION" ] && "$PG_BIN/pg_ctl" -D "$DATA_DIR" status >/dev/null 2>&1; then
  "$PG_BIN/pg_ctl" -D "$DATA_DIR" stop -m fast
else
  echo "The local PostgreSQL server is not running."
fi
