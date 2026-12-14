#!/usr/bin/env bash
# PawCare - backup strategy.
#
# Produces two files in backups/:
#   pawcare_<timestamp>.dump  - custom format, compressed, for pg_restore
#   pawcare_<timestamp>.sql   - plain SQL, readable and diff-able
#
# Usage:  ./backup/backup.sh
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] && set -a && . ./.env && set +a
DB="${PGDATABASE:-pawcare}"
STAMP="$(date +%Y%m%d_%H%M%S)"
mkdir -p backups

echo "==> pg_dump (custom format, compressed)"
pg_dump -d "$DB" --format=custom --compress=9 \
        --file="backups/pawcare_${STAMP}.dump"

echo "==> pg_dump (plain SQL)"
pg_dump -d "$DB" --format=plain --file="backups/pawcare_${STAMP}.sql"

echo "==> schema only (for the report / ER-diagram tools)"
pg_dump -d "$DB" --schema-only --file="backups/pawcare_${STAMP}_schema.sql"

ls -lh backups/pawcare_${STAMP}*
echo
echo "Restore with:  ./backup/restore.sh backups/pawcare_${STAMP}.dump"
