"""Apply snowflake/deploy/*.sql in name order, each file once.

KOMPASS_DB.OPS.MIGRATIONS records every applied file with its checksum. A file that was
applied and has since changed fails the run: add a new file instead of editing an old one.
Usage: python -m kompass.deploy [--dry-run]
"""

from __future__ import annotations

import hashlib
import sys
from pathlib import Path

DEPLOY_DIR = Path(__file__).resolve().parents[2] / "snowflake" / "deploy"

BOOTSTRAP = """
CREATE SCHEMA IF NOT EXISTS KOMPASS_DB.OPS WITH MANAGED ACCESS
  COMMENT = 'Kompass operations: migrations, eval results, monitoring views';
CREATE TABLE IF NOT EXISTS KOMPASS_DB.OPS.MIGRATIONS (
  file_name VARCHAR NOT NULL PRIMARY KEY,
  checksum VARCHAR NOT NULL,
  applied_at TIMESTAMP_NTZ NOT NULL DEFAULT SYSDATE()
);
"""


def checksum(text: str) -> str:
    return hashlib.sha256(text.replace("\r\n", "\n").encode()).hexdigest()


def plan(files: list[Path], applied: dict[str, str]) -> tuple[list[Path], list[str]]:
    """Return (files to apply, errors) given the already applied name -> checksum map."""
    todo, errors = [], []
    for f in sorted(files, key=lambda p: p.name):
        digest = checksum(f.read_text(encoding="utf-8"))
        if f.name not in applied:
            todo.append(f)
        elif applied[f.name] != digest:
            errors.append(f"{f.name} changed after it was applied; add a new file instead")
    return todo, errors


def main(argv: list[str]) -> int:
    from kompass.snow import connect, query

    dry_run = "--dry-run" in argv
    files = list(DEPLOY_DIR.glob("*.sql"))
    with connect() as conn:
        for _ in conn.execute_string(BOOTSTRAP):
            pass
        applied = {
            r["FILE_NAME"]: r["CHECKSUM"]
            for r in query(conn, "SELECT file_name, checksum FROM KOMPASS_DB.OPS.MIGRATIONS")
        }
        todo, errors = plan(files, applied)
        for e in errors:
            print(f"ERROR  {e}")
        if errors:
            return 1
        if not todo:
            print("Nothing to apply")
        for f in todo:
            text = f.read_text(encoding="utf-8")
            print(f"{'PLAN ' if dry_run else 'APPLY'}  {f.name}")
            if dry_run:
                continue
            for cur in conn.execute_string(text):
                if cur.description:
                    cols = [c[0] for c in cur.description]
                    for row in cur.fetchmany(20):
                        print("   ", dict(zip(cols, row)))
            query(
                conn,
                "INSERT INTO KOMPASS_DB.OPS.MIGRATIONS (file_name, checksum) VALUES (%s, %s)",
                (f.name, checksum(text)),
            )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
