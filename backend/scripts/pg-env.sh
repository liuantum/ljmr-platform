# Shared settings for the local PostgreSQL scripts. Sourced, not run.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATA_DIR="$ROOT/.local/postgres"
PG_PORT="${PG_PORT:-54330}"
PG_USER="ljmr"
PG_DB="ljmr"
# On macOS PostgreSQL refuses to start ("postmaster became multithreaded") when no valid locale is set.
if [ -z "${LC_ALL:-}" ] || ! locale -a 2>/dev/null | grep -qx "$LC_ALL"; then export LC_ALL="en_US.UTF-8"; fi
# Find the PostgreSQL binaries: $PG_BIN, then PATH, then Homebrew (postgresql@16 is not linked by default).
if [ -z "${PG_BIN:-}" ]; then
  if command -v initdb >/dev/null 2>&1; then
    PG_BIN="$(dirname "$(command -v initdb)")"
  else
    for candidate in /opt/homebrew/opt/postgresql@16/bin /usr/local/opt/postgresql@16/bin /opt/homebrew/opt/postgresql@17/bin /usr/local/opt/postgresql@17/bin /usr/lib/postgresql/16/bin /usr/lib/postgresql/17/bin "/Applications/Postgres.app/Contents/Versions/latest/bin"; do
      if [ -x "$candidate/initdb" ]; then PG_BIN="$candidate"; break; fi
    done
  fi
fi
if [ -z "${PG_BIN:-}" ] || [ ! -x "$PG_BIN/initdb" ]; then
  echo "PostgreSQL is not installed. On a Mac run: brew install postgresql@16" >&2
  exit 1
fi
