"""Read-only reports printed to the CI log.

Usage: python -m kompass.report <name> [<name> ...]
"""

from __future__ import annotations

import sys

REPORTS = {
    # AI credits per Kompass batch, from account usage (lags up to about 2 hours).
    "ai_cost": """
        SELECT query_tag, function_name, COUNT(DISTINCT query_id) AS queries,
               SUM(tokens) AS tokens, ROUND(SUM(token_credits), 4) AS credits
        FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AISQL_USAGE_HISTORY
        WHERE query_tag LIKE 'kompass:%'
        GROUP BY 1, 2 ORDER BY 1, 2""",
    # Full-run projection from the sample: credits per review times reviews still to enrich.
    "projection": """
        WITH sample_cost AS (
          SELECT SUM(token_credits) AS credits
          FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AISQL_USAGE_HISTORY
          WHERE query_tag = 'kompass:enrich:sample'),
        sample_n AS (
          SELECT COUNT_IF(batch = 'sample') AS sample_rows
          FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED),
        todo AS (
          SELECT COUNT(*) AS rows_left FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b
          WHERE b.has_text AND NOT EXISTS (
            SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
            WHERE e.review_id = b.review_id AND e.order_id = b.order_id))
        SELECT ROUND(sample_cost.credits, 4) AS sample_credits, sample_n.sample_rows, todo.rows_left,
               ROUND(sample_cost.credits / NULLIF(sample_n.sample_rows, 0) * todo.rows_left, 2) AS projected_credits
        FROM sample_cost, sample_n, todo""",
    # Rows for the label review: redacted text only.
    "sample_rows": """
        SELECT e.review_id, b.review_score, b.market_code, e.text_en_redacted,
               e.complaint_types, e.sentiment
        FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
        JOIN KOMPASS_DB.REVIEWS.REVIEWS_BASE b USING (review_id, order_id)
        WHERE e.batch = 'sample'
        ORDER BY HASH(e.review_id, 'review') LIMIT 60""",
    "objects": """
        SELECT table_schema, table_name, table_type, row_count
        FROM KOMPASS_DB.INFORMATION_SCHEMA.TABLES
        WHERE table_schema <> 'INFORMATION_SCHEMA' ORDER BY 1, 2""",
}


def main(names: list[str]) -> int:
    from kompass.snow import connect, query

    unknown = [n for n in names if n not in REPORTS]
    if not names or unknown:
        print(f"Reports: {', '.join(REPORTS)}")
        return 1
    with connect() as conn:
        for name in names:
            print(f"== {name}")
            try:
                for row in query(conn, REPORTS[name]):
                    print("  ", row)
            except Exception as exc:
                print("   ERROR", str(exc).splitlines()[0][:300])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
