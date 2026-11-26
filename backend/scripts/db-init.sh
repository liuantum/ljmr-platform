#!/usr/bin/env bash
# Creates the local PostgreSQL cluster and database (first run), starts it, and applies migrations.
set -euo pipefail
source "$(dirname "$0")/pg-env.sh"
mkdir -p "$ROOT/.local"
if [ ! -s "$DATA_DIR/PG_VERSION" ]; then
  "$PG_BIN/initdb" -D "$DATA_DIR" --username="$PG_USER" --auth-local=trust --auth-host=trust --encoding=UTF8 --locale=C
fi
bash "$ROOT/scripts/db-start.sh"
if ! "$PG_BIN/psql" -h 127.0.0.1 -p "$PG_PORT" -U "$PG_USER" -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='$PG_DB'" | grep -q 1; then
  "$PG_BIN/createdb" -h 127.0.0.1 -p "$PG_PORT" -U "$PG_USER" "$PG_DB"
fi
cd "$ROOT"
if [ ! -f .env ]; then cp .env.example .env; echo "Created backend/.env from .env.example"; fi
node --import tsx src/migrate.ts
echo "Local PostgreSQL is ready: postgresql://$PG_USER@127.0.0.1:$PG_PORT/$PG_DB"
