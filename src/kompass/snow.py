"""Snowflake connection from environment variables (key-pair only, no passwords)."""

from __future__ import annotations

import os
from contextlib import contextmanager
from typing import Iterator

REQUIRED = ("SNOWFLAKE_ACCOUNT", "SNOWFLAKE_USER", "SNOWFLAKE_PRIVATE_KEY_PATH")


def settings() -> dict:
    missing = [name for name in REQUIRED if not os.environ.get(name)]
    if missing:
        raise SystemExit(f"Missing environment variables: {', '.join(missing)}")
    return {
        "account": os.environ["SNOWFLAKE_ACCOUNT"],
        "user": os.environ["SNOWFLAKE_USER"],
        "authenticator": "SNOWFLAKE_JWT",
        "private_key_file": os.environ["SNOWFLAKE_PRIVATE_KEY_PATH"],
        # passphrase.txt ends with a newline; a copied secret often keeps it.
        "private_key_file_pwd": (os.environ.get("SNOWFLAKE_PRIVATE_KEY_PASSPHRASE") or "").strip() or None,
        "role": os.environ.get("SNOWFLAKE_ROLE", "KOMPASS_DEPLOYER"),
        "warehouse": os.environ.get("SNOWFLAKE_WAREHOUSE", "TRANSFORM_WH"),
        "session_parameters": {"QUERY_TAG": "kompass"},
    }


@contextmanager
def connect() -> Iterator:
    import snowflake.connector

    conn = snowflake.connector.connect(**settings())
    try:
        yield conn
    finally:
        conn.close()


def query(conn, sql: str, params: tuple | dict | None = None) -> list[dict]:
    cur = conn.cursor()
    try:
        cur.execute(sql, params)
        if cur.description is None:
            return []
        cols = [c[0] for c in cur.description]
        return [dict(zip(cols, row)) for row in cur.fetchall()]
    finally:
        cur.close()
