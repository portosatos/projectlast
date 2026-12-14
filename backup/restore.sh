#!/usr/bin/env bash
# PawCare - restore from a backup produced by backup.sh
#
# Usage:  ./backup/restore.sh backups/pawcare_20260101_120000.dump [target_db]
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] && set -a && . ./.env && set +a

DUMP="${1:-}"
TARGET="${2:-pawcare_restored}"
[ -n "$DUMP" ] || { echo "usage: $0 <dump-file> [target_db]" >&2; exit 1; }
[ -f "$DUMP" ] || { echo "file not found: $DUMP" >&2; exit 1; }

echo "==> recreating database $TARGET"
psql -d postgres -v ON_ERROR_STOP=1 -q \
     -c "DROP DATABASE IF EXISTS $TARGET;" -c "CREATE DATABASE $TARGET;"

case "$DUMP" in
  *.dump)
    echo "==> pg_restore --jobs=2"
    pg_restore -d "$TARGET" --no-owner --jobs=2 "$DUMP"
    ;;
  *.sql)
    echo "==> psql -f"
    psql -d "$TARGET" -v ON_ERROR_STOP=1 -q -f "$DUMP"
    ;;
  *) echo "unknown file type: $DUMP" >&2; exit 1 ;;
esac

echo "==> verifying the restored copy"
psql -d "$TARGET" -q -c "SELECT 'pets' AS t, count(*) FROM pets
                         UNION ALL SELECT 'visits',   count(*) FROM visits
                         UNION ALL SELECT 'invoices', count(*) FROM invoices
                         UNION ALL SELECT 'payments', count(*) FROM payments;"
echo "Restored into database: $TARGET"
