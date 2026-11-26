#!/usr/bin/env bash
# Starts the project's local PostgreSQL server if it is not already running.
set -euo pipefail
source "$(dirname "$0")/pg-env.sh"
if [ ! -s "$DATA_DIR/PG_VERSION" ]; then
  echo "The local database has not been created yet. Run: npm run db:init" >&2
  exit 1
fi
if ! "$PG_BIN/pg_ctl" -D "$DATA_DIR" status >/dev/null 2>&1; then
  "$PG_BIN/pg_ctl" -D "$DATA_DIR" -l "$ROOT/.local/postgres.log" -w -o "-p $PG_PORT -h 127.0.0.1 -k /tmp" start
fi
echo "Local PostgreSQL is running at 127.0.0.1:$PG_PORT"
