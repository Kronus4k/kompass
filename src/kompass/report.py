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
    # Headline findings for the README, from the same weighted definitions as SV_REVIEWS.
    "headline_markets": """
        SELECT market_code, SUM(IFF(is_enriched, 1, 0)) AS analysed,
               ROUND(100 * SUM(IFF(has_complaint, sample_weight, 0)) / NULLIF(SUM(IFF(is_enriched, sample_weight, 0)), 0), 2) AS complaint_rate_pct,
               ROUND(100 * SUM(IFF(is_late_delivery OR is_not_delivered, sample_weight, 0)) / NULLIF(SUM(IFF(is_enriched, sample_weight, 0)), 0), 2) AS delivery_problem_pct,
               ROUND(AVG(review_score), 2) AS avg_score
        FROM KOMPASS_DB.SERVE.REVIEW_FACTS GROUP BY 1 ORDER BY complaint_rate_pct DESC""",
    "headline_types": """
        SELECT f.value::VARCHAR AS complaint_type,
               ROUND(100 * SUM(r.sample_weight) / (SELECT SUM(sample_weight) FROM KOMPASS_DB.SERVE.REVIEW_FACTS WHERE is_enriched), 2) AS share_pct
        FROM KOMPASS_DB.SERVE.REVIEW_FACTS r, LATERAL FLATTEN(r.complaint_types) f
        WHERE r.is_enriched GROUP BY 1 ORDER BY 2 DESC""",
    "headline_churn": """
        SELECT has_complaint, SUM(IFF(is_enriched, 1, 0)) AS analysed,
               ROUND(100 * SUM(IFF(has_later_order, sample_weight, 0)) / NULLIF(SUM(sample_weight), 0), 2) AS repeat_pct
        FROM KOMPASS_DB.SERVE.REVIEW_FACTS WHERE is_enriched GROUP BY 1""",
    "headline_late": """
        SELECT delivered_late, SUM(IFF(is_enriched, 1, 0)) AS analysed,
               ROUND(100 * SUM(IFF(has_complaint, sample_weight, 0)) / NULLIF(SUM(sample_weight), 0), 2) AS complaint_rate_pct,
               ROUND(AVG(review_score), 2) AS avg_score
        FROM KOMPASS_DB.SERVE.REVIEW_FACTS WHERE is_enriched GROUP BY 1""",
    # AI spend this month (all users) and today by user, against the Slussen AI quota (D1.24).
    "ai_month": """
        SELECT service_type, ROUND(SUM(credits_billed), 3) AS credits_billed_month
        FROM SNOWFLAKE.ACCOUNT_USAGE.METERING_DAILY_HISTORY
        WHERE usage_date >= DATE_TRUNC('month', CURRENT_DATE()) AND service_type ILIKE '%AI%'
        GROUP BY 1 ORDER BY 2 DESC""",
    "ai_today_by_user": """
        SELECT u.name AS user_name, ROUND(SUM(h.token_credits), 3) AS ai_function_credits_today
        FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AISQL_USAGE_HISTORY h
        LEFT JOIN SNOWFLAKE.ACCOUNT_USAGE.USERS u ON u.user_id = h.user_id
        WHERE h.usage_time >= DATE_TRUNC('day', CONVERT_TIMEZONE('UTC', CURRENT_TIMESTAMP()))::TIMESTAMP_NTZ
        GROUP BY 1 ORDER BY 2 DESC""",
    "ai_month_by_user": """
        SELECT u.name AS user_name, ROUND(SUM(h.token_credits), 3) AS ai_function_credits_month
        FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AISQL_USAGE_HISTORY h
        LEFT JOIN SNOWFLAKE.ACCOUNT_USAGE.USERS u ON u.user_id = h.user_id
        WHERE h.usage_time >= DATE_TRUNC('month', CURRENT_DATE())
        GROUP BY 1 ORDER BY 2 DESC""",
    "objects": """
        SELECT table_schema, table_name, table_type, row_count
        FROM KOMPASS_DB.INFORMATION_SCHEMA.TABLES
        WHERE table_schema <> 'INFORMATION_SCHEMA' ORDER BY 1, 2""",
    "issue_test": "CALL KOMPASS_DB.OPS.REQUEST_GITHUB_ISSUE('Test: Kompass REST tool end to end', 'Queued from CI to test the issue outbox. Safe to close.')",
    "outbox": "SELECT request_id, requested_at, requested_by, title, status, issue_url, error FROM KOMPASS_DB.OPS.ISSUE_OUTBOX ORDER BY request_id DESC LIMIT 20",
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
