#!/usr/bin/env bash
# PawCare - start the web application.
set -euo pipefail
cd "$(dirname "$0")"

[ -f .env ] && set -a && . ./.env && set +a

export PGHOST="${PGHOST:-localhost}"
export PGPORT="${PGPORT:-5432}"
export PGDATABASE="${PGDATABASE:-pawcare}"
export PGUSER="${PGUSER:-$(whoami)}"
export PORT="${PORT:-5000}"
export PYTHONPATH="$PWD/app"

PY=./.venv/bin/python
[ -x "$PY" ] || PY=python3

echo "PawCare -> http://127.0.0.1:$PORT   (Ctrl+C to stop)"
exec "$PY" app/webapp.py
