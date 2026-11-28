"""Read-only smoke test: who am I, where am I, can I read Slussen, which Cortex features exist.

Usage: python -m kompass.smoke   (exit 1 if a required check fails)
The two AI function calls cost a few tokens each.
"""

from __future__ import annotations

import sys

# (label, sql, required)
CHECKS = [
    ("session", "SELECT CURRENT_ROLE() AS role, CURRENT_REGION() AS region, "
                "CURRENT_WAREHOUSE() AS warehouse, CURRENT_VERSION() AS version", True),
    ("kompass database", "SHOW DATABASES LIKE 'KOMPASS_DB'", True),
    ("slussen bronze reviews", "SELECT COUNT(*) AS reviews, COUNT(review_comment_message) AS with_text "
                               "FROM ECOM_DB.BRONZE.OLIST_ORDER_REVIEWS", True),
    ("slussen gold orders (RAP sees all markets)",
     "SELECT COUNT(DISTINCT market_code) AS markets, COUNT(*) AS orders FROM ECOM_DB.GOLD.FCT_ORDERS", True),
    ("AI_SENTIMENT", "SELECT AI_SENTIMENT('O produto chegou quebrado') AS result", True),
    ("AI_TRANSLATE", "SELECT AI_TRANSLATE('O produto chegou quebrado', 'pt', 'en') AS result", True),
    ("Cortex Search", "SHOW CORTEX SEARCH SERVICES IN DATABASE KOMPASS_DB", True),
    ("Cortex Agents", "SHOW AGENTS IN DATABASE KOMPASS_DB", True),
    ("MCP servers", "SHOW MCP SERVERS IN DATABASE KOMPASS_DB", True),
    ("cross-region inference", "SHOW PARAMETERS LIKE 'CORTEX_ENABLED_CROSS_REGION' IN ACCOUNT", False),
]


def main() -> int:
    from kompass.snow import connect, query

    failed = 0
    with connect() as conn:
        for label, sql, required in CHECKS:
            try:
                rows = query(conn, sql)
                shown = rows[:3] if rows else "(no rows, command works)"
                print(f"OK     {label}: {shown}")
            except Exception as exc:  # report every check, then decide
                msg = str(exc).splitlines()[0][:200]
                print(f"{'FAIL ' if required else 'WARN '}  {label}: {msg}")
                failed += required
    print("SMOKE PASSED" if not failed else f"SMOKE FAILED: {failed} required check(s)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
