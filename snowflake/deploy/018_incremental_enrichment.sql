-- Incremental enrichment: reviews that arrive after the one-off backfill are added to
-- REVIEWS_BASE and enriched by a daily task, behind the same kind of cost gate as file 011.
-- Why no stream: a stream on Slussen's Bronze table needs change tracking on it, which only its
-- owner may enable, and Kompass never changes Slussen (K1.1). An anti-join on the contract key
-- (review_id + order_id) finds new rows instead, which is just as exact for an append-only table.
-- New base rows carry added_at; the one-off backfill keeps NULL, so the 37,000 backfill reviews
-- outside the stratified sample are never picked up by this procedure.
-- The task is created SUSPENDED: resuming it needs EXECUTE TASK, an account privilege that only
-- an admin grants (docs: README, Roadmap). Test below with a scratch source table and one review.
ALTER TABLE KOMPASS_DB.REVIEWS.REVIEWS_BASE ADD COLUMN IF NOT EXISTS added_at TIMESTAMP_NTZ
  COMMENT 'When the incremental procedure added the row; NULL for the one-off backfill';

CREATE OR REPLACE PROCEDURE KOMPASS_DB.REVIEWS.ENRICH_NEW_REVIEWS(
  SOURCE_TABLE VARCHAR, MAX_ROWS INTEGER, CEILING_CREDITS FLOAT)
RETURNS VARCHAR
LANGUAGE SQL
COMMENT = 'Adds new reviews from SOURCE_TABLE to REVIEWS_BASE, then enriches up to MAX_ROWS of them if the projected AI credits stay under CEILING_CREDITS'
EXECUTE AS CALLER
AS
$$
DECLARE
  new_base INTEGER DEFAULT 0;
  to_enrich INTEGER DEFAULT 0;
  per_row FLOAT;
  projected FLOAT;
  not_measured EXCEPTION (-20001, 'No measured AI cost per review yet (account usage)');
  over_ceiling EXCEPTION (-20002, 'Projected AI credits for this run are above the ceiling');
BEGIN
  ALTER SESSION SET AI_SQL_ERROR_HANDLING_USE_FAIL_ON_ERROR = FALSE;

  -- 1. New base rows: same shape and rules as file 002, only keys not yet in REVIEWS_BASE.
  INSERT INTO KOMPASS_DB.REVIEWS.REVIEWS_BASE (
    review_id, order_id, review_score, title_pt, message_pt, text_pt, has_text, order_date_local,
    order_month, market_code, category, customer_unique_id, order_status, is_gmv_order,
    customer_order_number, delivered_late, has_later_order, added_at)
  SELECT
    r.review_id, r.order_id, r.review_score, r.title_pt, r.message_pt,
    NULLIF(ARRAY_TO_STRING(ARRAY_CONSTRUCT_COMPACT(r.title_pt, r.message_pt), '. '), ''),
    (r.title_pt IS NOT NULL OR r.message_pt IS NOT NULL),
    o.order_date_local, DATE_TRUNC('month', o.order_date_local)::DATE, o.market_code,
    COALESCE(c.category, 'unknown'), o.customer_unique_id, o.order_status, o.is_gmv_order,
    o.customer_order_number, COALESCE(o.delivered_late, FALSE), o.has_later_order, SYSDATE()
  FROM (
    SELECT review_id, order_id, review_score,
           NULLIF(TRIM(review_comment_title), '') AS title_pt,
           NULLIF(TRIM(review_comment_message), '') AS message_pt
    FROM IDENTIFIER(:source_table)
    QUALIFY ROW_NUMBER() OVER (PARTITION BY review_id, order_id
                               ORDER BY review_answer_timestamp DESC, _loaded_at DESC, _file_row_number DESC) = 1
  ) r
  JOIN (
    SELECT order_id, order_date_local, market_code, customer_unique_id, order_status, is_gmv_order,
           customer_order_number,
           order_delivered_customer_ts::DATE > order_estimated_delivery_date AS delivered_late,
           LEAD(order_purchase_ts) OVER (PARTITION BY customer_unique_id
                                         ORDER BY order_purchase_ts, order_id) IS NOT NULL AS has_later_order
    FROM ECOM_DB.GOLD.FCT_ORDERS
  ) o ON o.order_id = r.order_id
  LEFT JOIN (
    SELECT i.order_id, p.category
    FROM ECOM_DB.GOLD.FCT_ORDER_ITEMS i
    JOIN ECOM_DB.GOLD.DIM_PRODUCT p ON p.product_id = i.product_id
    GROUP BY i.order_id, p.category
    QUALIFY ROW_NUMBER() OVER (PARTITION BY i.order_id ORDER BY SUM(i.item_value) DESC, p.category) = 1
  ) c ON c.order_id = r.order_id
  WHERE NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE x
                    WHERE x.review_id = r.review_id AND x.order_id = r.order_id);
  new_base := SQLROWCOUNT;

  -- 2. How many new reviews with text wait for enrichment (at most MAX_ROWS this run).
  SELECT COUNT(*) INTO :to_enrich FROM (
    SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b
    WHERE b.added_at IS NOT NULL AND b.has_text
      AND NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
                      WHERE e.review_id = b.review_id AND e.order_id = b.order_id)
    QUALIFY ROW_NUMBER() OVER (ORDER BY b.added_at, b.review_id) <= :max_rows);
  IF (to_enrich = 0) THEN
    RETURN 'New base rows: ' || new_base || '; nothing to enrich';
  END IF;

  -- 3. Cost gate: measured credits per review of the stratified run (translate, redact, classify).
  SELECT SUM(h.token_credits) / NULLIF((SELECT COUNT(*) FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
                                        WHERE batch = 'stratified'), 0)
    INTO :per_row
  FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AISQL_USAGE_HISTORY h
  WHERE h.query_tag = 'kompass:enrich:stratified'
    AND h.function_name IN ('AI_TRANSLATE', 'AI_REDACT', 'AI_CLASSIFY');
  IF (per_row IS NULL OR per_row = 0) THEN
    RAISE not_measured;
  END IF;
  projected := per_row * to_enrich;
  IF (projected > ceiling_credits) THEN
    RAISE over_ceiling;
  END IF;

  -- 4. Enrich: translate, redact, classify (v2 labels), then the label rules of file 014.
  ALTER SESSION SET QUERY_TAG = 'kompass:enrich:incremental';
  INSERT INTO KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED (review_id, order_id, batch, text_en, translated_at)
  SELECT b.review_id, b.order_id, 'incremental', AI_TRANSLATE(b.text_pt, 'pt', 'en'), SYSDATE()
  FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b
  WHERE b.added_at IS NOT NULL AND b.has_text
    AND NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
                    WHERE e.review_id = b.review_id AND e.order_id = b.order_id)
  QUALIFY ROW_NUMBER() OVER (ORDER BY b.added_at, b.review_id) <= :max_rows;

  UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
  SET text_en_redacted = AI_REDACT(text_en)
  WHERE batch = 'incremental' AND text_en IS NOT NULL AND text_en_redacted IS NULL;

  UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
  SET complaint_types = AI_CLASSIFY(
      text_en_redacted,
      [
        {'label': 'late_delivery', 'description': 'The order arrived, but after the promised date or slower than expected'},
        {'label': 'not_delivered', 'description': 'The order has not arrived at all, or the customer is still waiting for it'},
        {'label': 'wrong_item', 'description': 'A different product, model, colour or size arrived than the one ordered; not a short shipment'},
        {'label': 'missing_items', 'description': 'Fewer items or units arrived than ordered, or parts of the product are missing'},
        {'label': 'damaged_or_defective', 'description': 'The product arrived broken or damaged, or does not work'},
        {'label': 'poor_quality', 'description': 'The product works but its quality is lower than described or expected'},
        {'label': 'seller_communication', 'description': 'Hard to reach the seller or store, no answer, or unhelpful support'},
        {'label': 'refund_or_return', 'description': 'Asks for, or struggles to get, a refund, return, exchange or cancellation'},
        {'label': 'price_or_value', 'description': 'Complains that the price, fees or value for money is bad; positive price remarks are praise'},
        {'label': 'praise', 'description': 'Positive feedback, including a grade such as 10 or nota 10, fast delivery, good product'},
        {'label': 'other', 'description': 'Use only when no other label fits, for example a neutral, unclear or very short comment'}
      ],
      {'task_description': 'Classify an e-commerce customer review by every problem or praise it mentions. Use other only when nothing else fits.',
       'output_mode': 'multi'}
    ):labels::ARRAY,
    enriched_at = SYSDATE()
  WHERE batch = 'incremental' AND text_en_redacted IS NOT NULL AND enriched_at IS NULL;

  UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
  SET complaint_types = ARRAY_CONSTRUCT('other')
  WHERE batch = 'incremental' AND enriched_at IS NOT NULL AND ARRAY_SIZE(complaint_types) = 0;

  UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
  SET complaint_types_ai = complaint_types
  WHERE batch = 'incremental' AND complaint_types_ai IS NULL AND complaint_types IS NOT NULL;

  UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = ARRAY_REMOVE(complaint_types, 'late_delivery'::VARIANT)
WHERE ARRAY_CONTAINS('not_delivered'::VARIANT, complaint_types)
  AND ARRAY_CONTAINS('late_delivery'::VARIANT, complaint_types);

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = ARRAY_REMOVE(complaint_types, 'wrong_item'::VARIANT)
WHERE ARRAY_CONTAINS('missing_items'::VARIANT, complaint_types)
  AND ARRAY_CONTAINS('wrong_item'::VARIANT, complaint_types);

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = ARRAY_REMOVE(complaint_types, 'other'::VARIANT)
WHERE ARRAY_CONTAINS('other'::VARIANT, complaint_types) AND ARRAY_SIZE(complaint_types) > 1;

  ALTER SESSION UNSET QUERY_TAG;
  RETURN 'New base rows: ' || new_base || '; enriched: ' || to_enrich
         || '; projected credits: ' || ROUND(projected, 4);
END;
$$;

-- Daily at 03:00 UTC, created suspended (ALTER TASK ... RESUME after an admin grants EXECUTE TASK).
CREATE TASK IF NOT EXISTS KOMPASS_DB.REVIEWS.ENRICH_NEW_REVIEWS_DAILY
  WAREHOUSE = TRANSFORM_WH
  SCHEDULE = 'USING CRON 0 3 * * * UTC'
  COMMENT = 'Enriches new Bronze reviews, at most 200 a day and 0.5 AI credits a run'
AS
  CALL KOMPASS_DB.REVIEWS.ENRICH_NEW_REVIEWS('ECOM_DB.BRONZE.OLIST_ORDER_REVIEWS', 200, 0.5);

-- Test: one synthetic review on a real Gold order that has none, from a scratch source table.
CREATE OR REPLACE TABLE KOMPASS_DB.REVIEWS.TEST_REVIEWS_SOURCE AS
SELECT * FROM ECOM_DB.BRONZE.OLIST_ORDER_REVIEWS LIMIT 0;

INSERT INTO KOMPASS_DB.REVIEWS.TEST_REVIEWS_SOURCE
  (review_id, order_id, review_score, review_comment_title, review_comment_message,
   review_creation_date, review_answer_timestamp, _file_row_number)
SELECT 'test-incremental-001', o.order_id, 2, NULL,
       'O pedido chegou atrasado e a caixa veio amassada.', SYSDATE(), SYSDATE(), 1
FROM ECOM_DB.GOLD.FCT_ORDERS o
WHERE NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b WHERE b.order_id = o.order_id)
ORDER BY o.order_id
LIMIT 1;

CALL KOMPASS_DB.REVIEWS.ENRICH_NEW_REVIEWS('KOMPASS_DB.REVIEWS.TEST_REVIEWS_SOURCE', 1, 0.05);

-- Expect one row: translated, redacted, classified (late_delivery and damaged_or_defective).
SELECT e.batch, b.market_code, e.text_en_redacted, e.complaint_types, b.added_at IS NOT NULL AS has_added_at
FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
JOIN KOMPASS_DB.REVIEWS.REVIEWS_BASE b USING (review_id, order_id)
WHERE e.review_id = 'test-incremental-001';

EXECUTE IMMEDIATE $$
DECLARE
  test_failed EXCEPTION (-20003, 'TEST FAILED: the test review was not enriched');
BEGIN
  IF ((SELECT COUNT(*) FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
       WHERE review_id = 'test-incremental-001' AND complaint_types IS NOT NULL) <> 1) THEN
    RAISE test_failed;
  END IF;
  RETURN 'TEST PASSED: incremental enrichment works end to end';
END;
$$;

-- Clean up the test row and the scratch table.
DELETE FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED WHERE review_id = 'test-incremental-001';
DELETE FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE WHERE review_id = 'test-incremental-001';
DROP TABLE IF EXISTS KOMPASS_DB.REVIEWS.TEST_REVIEWS_SOURCE;
SHOW TASKS IN SCHEMA KOMPASS_DB.REVIEWS;
