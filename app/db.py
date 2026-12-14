"""Database access layer for PawCare.

Deliberately thin: the application writes plain SQL, there is no ORM.
This is a databases course - the SQL is the point.

Two drivers are supported and detected automatically:
  * psycopg2  - the usual choice, ships as a pre-built wheel (psycopg2-binary)
  * pg8000    - pure Python, needs no compiler at all; used as a fallback
Both speak DB-API 2.0 with paramstyle "format", so the same "%s" placeholders
work with either one.
"""

from __future__ import annotations

import os
from contextlib import contextmanager

DRIVER = None
_connect = None

# PAWCARE_DRIVER=pg8000 forces the pure-Python driver (useful for testing, or
# if the compiled one misbehaves on a particular machine).
_forced = os.environ.get("PAWCARE_DRIVER", "").strip().lower()

if _forced != "pg8000":
    try:                                 # preferred
        import psycopg2                  # type: ignore
        DRIVER = "psycopg2"
        _connect = psycopg2.connect
    except ImportError:
        pass

if _connect is None:                     # fallback, or forced
    try:
        import pg8000.dbapi              # type: ignore
        DRIVER = "pg8000"
        _connect = pg8000.dbapi.connect
    except ImportError:
        raise SystemExit(
            "Не найден драйвер PostgreSQL.\n"
            "Установите один из них:\n"
            "    pip install psycopg2-binary\n"
            "    pip install pg8000          # чистый Python, без компиляции\n"
        )


def _conn_params() -> dict:
    params = {
        "host": os.environ.get("PGHOST", "localhost"),
        "port": int(os.environ.get("PGPORT", "5432")),
        "database": os.environ.get("PGDATABASE", "pawcare"),
        "user": os.environ.get("PGUSER") or os.environ.get("USER") or "postgres",
    }
    password = os.environ.get("PGPASSWORD")
    if password:
        params["password"] = password
    return params


def connect():
    """Open a new connection."""
    return _connect(**_conn_params())


def _rows_as_dicts(cur) -> list[dict]:
    if cur.description is None:
        return []
    columns = [d[0] for d in cur.description]
    return [dict(zip(columns, row)) for row in cur.fetchall()]


@contextmanager
def cursor(conn, actor: str | None = None):
    """Yield a cursor; optionally tell the database who is acting (for audit_log)."""
    cur = conn.cursor()
    try:
        if actor:
            # SET LOCAL is transaction-scoped - exactly the lifetime we want.
            cur.execute("SELECT set_config('app.current_user', %s, true)", (actor,))
        yield cur
    finally:
        cur.close()


# ---------------------------------------------------------------------------
# Convenience helpers used by the views
# ---------------------------------------------------------------------------

def query(conn, sql: str, params: tuple = (), actor: str | None = None) -> list[dict]:
    with cursor(conn, actor) as cur:
        cur.execute(sql, params)
        return _rows_as_dicts(cur)


def query_one(conn, sql: str, params: tuple = (), actor: str | None = None):
    rows = query(conn, sql, params, actor)
    return rows[0] if rows else None


def scalar(conn, sql: str, params: tuple = (), actor: str | None = None):
    row = query_one(conn, sql, params, actor)
    if not row:
        return None
    return next(iter(row.values()))


def execute(conn, sql: str, params: tuple = (), actor: str | None = None) -> int:
    """Run a statement inside its own transaction and COMMIT it."""
    with cursor(conn, actor) as cur:
        cur.execute(sql, params)
        affected = cur.rowcount
    conn.commit()
    return affected


def call(conn, sql: str, params: tuple = (), actor: str | None = None):
    """Call a stored function, COMMIT, and return its single result value."""
    with cursor(conn, actor) as cur:
        cur.execute(sql, params)
        row = cur.fetchone()
    conn.commit()
    return row[0] if row else None


def db_error_message(exc: Exception) -> str:
    """Turn a driver exception into the message our functions RAISE."""
    # psycopg2 exposes .diag.message_primary, pg8000 carries a dict in args[0].
    diag = getattr(exc, "diag", None)
    if diag is not None and getattr(diag, "message_primary", None):
        return diag.message_primary
    arg = exc.args[0] if exc.args else ""
    if isinstance(arg, dict):                      # pg8000
        return arg.get("M") or arg.get("message") or str(exc)
    text = str(exc).strip()
    # psycopg2 appends CONTEXT/DETAIL lines - keep only the first one.
    return text.split("\n")[0] if text else "Ошибка базы данных"
