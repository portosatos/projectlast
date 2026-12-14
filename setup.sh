#!/usr/bin/env bash
# PawCare - one-command setup: create the database, load schema + demo data,
# install the Python dependencies into a local virtualenv.
#
#   ./setup.sh
#
set -euo pipefail
cd "$(dirname "$0")"

GREEN=$'\033[0;32m'; YELLOW=$'\033[0;33m'; RED=$'\033[0;31m'; OFF=$'\033[0m'
say()  { echo "${GREEN}==>${OFF} $*"; }
warn() { echo "${YELLOW}--> $*${OFF}"; }
die()  { echo "${RED}!!! $*${OFF}" >&2; exit 1; }

# ---------------------------------------------------------------- PostgreSQL
if ! command -v psql >/dev/null 2>&1; then
  warn "psql not found in PATH."
  for d in /Applications/Postgres.app/Contents/Versions/*/bin \
           /usr/local/opt/postgresql*/bin /opt/homebrew/opt/postgresql*/bin; do
    if [ -x "$d/psql" ]; then export PATH="$d:$PATH"; say "using psql from $d"; break; fi
  done
fi
command -v psql >/dev/null 2>&1 || die "PostgreSQL is not installed. Install Postgres.app \
(https://postgresapp.com) or run: brew install postgresql@16"

export PGHOST="${PGHOST:-localhost}"
export PGPORT="${PGPORT:-5432}"
export PGUSER="${PGUSER:-$(whoami)}"
DB="${PGDATABASE:-pawcare}"

say "server: $PGHOST:$PGPORT, user: $PGUSER, database: $DB"
pg_isready -q || die "PostgreSQL server is not running (start Postgres.app or \
'brew services start postgresql@16')"

# -------------------------------------------------------------------- schema
# "... does not exist, skipping" notices are expected on a clean install.
export PGOPTIONS="--client-min-messages=warning"

say "creating database $DB (existing one will be dropped)"
psql -d postgres -v ON_ERROR_STOP=1 -q -c "DROP DATABASE IF EXISTS $DB;" \
                                     -c "CREATE DATABASE $DB;"

for f in sql/01_schema.sql sql/02_indexes.sql sql/03_functions_triggers.sql \
         sql/04_views.sql sql/05_security.sql sql/06_seed.sql; do
  say "loading $f"
  PGCLIENTENCODING=UTF8 psql -d "$DB" -v ON_ERROR_STOP=1 -q -f "$f" >/dev/null
done

say "database ready:"
psql -d "$DB" -q -c "SELECT 'patients' AS what, count(*) FROM pets
                     UNION ALL SELECT 'visits',   count(*) FROM visits
                     UNION ALL SELECT 'invoices', count(*) FROM invoices;"

# -------------------------------------------------------------------- Python
PY=python3
command -v $PY >/dev/null 2>&1 || die "python3 not found (install Xcode Command Line Tools: xcode-select --install)"

# The database is ready at this point; a problem with the virtualenv must not
# undo that, so the Python part is allowed to fail with a clear message.
set +e
if [ ! -d .venv ]; then
  say "creating virtualenv .venv"
  $PY -m venv .venv || warn "could not create .venv - will install into the system Python"
fi

if [ -x ./.venv/bin/pip ]; then
  PIP=./.venv/bin/pip
else
  PIP="$PY -m pip"
fi

say "installing Python packages"
$PIP install --quiet --upgrade pip >/dev/null 2>&1
$PIP install --quiet -r requirements.txt || {
  warn "full install failed - falling back to the pure-Python driver"
  $PIP install --quiet Flask pg8000 || die "could not install Flask. Try: $PY -m pip install --user Flask pg8000"
}
set -e

[ -f .env ] || { cp .env.example .env; say "created .env from .env.example"; }

echo
say "Setup complete. Start the application with:  ./run.sh"
say "Then open http://127.0.0.1:5000  (admin@pawcare.kg / pawcare123)"
