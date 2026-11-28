-- Stratified enrichment, batch 'stratified': up to 1,200 reviews with text per market,
-- picked by hash (stable), all of Norte's 892. Replaces a full run of all 42,182 reviews,
-- which the sample's measured cost projected at about 67 credits against a 10-credit ceiling
-- (docs/decisions.md K1.11). 1,200 per market gives about +/- 2.3 points on a 20% rate at 95%.
-- Cross-market rates use sample weights (SERVE.REVIEW_FACTS.sample_weight, file 012).
-- AI_SENTIMENT is dropped: sentiment comes from the review score, which every review has.
-- The sample is classified again with the v2 label descriptions (docs/label_review.md).
ALTER SESSION SET AI_SQL_ERROR_HANDLING_USE_FAIL_ON_ERROR = FALSE;

CREATE TABLE IF NOT EXISTS KOMPASS_DB.REVIEWS.ENRICH_SCOPE
  COMMENT = 'Reviews chosen for AI enrichment: up to 1,200 with text per market, by hash, plus the first sample'
AS
SELECT review_id, order_id, market_code
FROM (
  SELECT b.review_id, b.order_id, b.market_code,
         ROW_NUMBER() OVER (PARTITION BY b.market_code
                            ORDER BY IFF(e.review_id IS NOT NULL, 0, 1), HASH(b.review_id, b.order_id)) AS rn
  FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b
  LEFT JOIN KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
    ON e.review_id = b.review_id AND e.order_id = b.order_id AND e.batch = 'sample'
  WHERE b.has_text
)
WHERE rn <= 1200
UNION
SELECT review_id, order_id, b.market_code
FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
JOIN KOMPASS_DB.REVIEWS.REVIEWS_BASE b USING (review_id, order_id)
WHERE e.batch = 'sample';

EXECUTE IMMEDIATE $$
DECLARE
  ceiling_credits FLOAT DEFAULT 10;
  per_row FLOAT;
  classify_per_row FLOAT;
  sample_rows INTEGER;
  rows_new INTEGER;
  projected FLOAT;
  not_measured EXCEPTION (-20001, 'Sample AI usage not visible in account usage yet; rerun later');
  over_ceiling EXCEPTION (-20002, 'Projected AI credits are above the ceiling');
BEGIN
  SELECT COUNT(*) INTO :sample_rows FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED WHERE batch = 'sample';
  SELECT COALESCE(SUM(token_credits), 0) / NULLIF(:sample_rows, 0),
         COALESCE(SUM(IFF(function_name = 'AI_CLASSIFY', token_credits, 0)), 0) / NULLIF(:sample_rows, 0)
    INTO :per_row, :classify_per_row
  FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AISQL_USAGE_HISTORY
  WHERE query_tag = 'kompass:enrich:sample'
    AND function_name IN ('AI_TRANSLATE', 'AI_REDACT', 'AI_CLASSIFY');
  IF (per_row IS NULL OR per_row = 0) THEN
    RAISE not_measured;
  END IF;
  SELECT COUNT(*) INTO :rows_new
  FROM KOMPASS_DB.REVIEWS.ENRICH_SCOPE s
  WHERE NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
                    WHERE e.review_id = s.review_id AND e.order_id = s.order_id);
  projected := per_row * rows_new + classify_per_row * sample_rows;
  IF (projected > ceiling_credits) THEN
    RAISE over_ceiling;
  END IF;
  RETURN 'Cost gate passed: projected ' || ROUND(projected, 2) || ' credits for ' || rows_new
         || ' new reviews plus reclassifying ' || sample_rows || ' (ceiling ' || ceiling_credits || ')';
END;
$$;

ALTER SESSION SET QUERY_TAG = 'kompass:enrich:stratified';

INSERT INTO KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED (review_id, order_id, batch, text_en, translated_at)
SELECT b.review_id, b.order_id, 'stratified', AI_TRANSLATE(b.text_pt, 'pt', 'en'), SYSDATE()
FROM KOMPASS_DB.REVIEWS.ENRICH_SCOPE s
JOIN KOMPASS_DB.REVIEWS.REVIEWS_BASE b USING (review_id, order_id)
WHERE NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
                  WHERE e.review_id = s.review_id AND e.order_id = s.order_id);

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET text_en_redacted = AI_REDACT(text_en)
WHERE batch = 'stratified' AND text_en IS NOT NULL AND text_en_redacted IS NULL;

-- Label descriptions v2, for every row (the sample's v1 labels are cleared first).
UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = NULL, enriched_at = NULL
WHERE batch = 'sample';
UPDATE KOMPASS_DB.REVIEWS.COMPLAINT_TYPES t
SET description = v.description
FROM (SELECT column1 AS label, column2 AS description FROM VALUES
  ('late_delivery', 'The order arrived, but after the promised date or slower than expected'),
  ('not_delivered', 'The order has not arrived at all, or the customer is still waiting for it'),
  ('wrong_item', 'A different product, model, colour or size arrived than the one ordered; not a short shipment'),
  ('missing_items', 'Fewer items or units arrived than ordered, or parts of the product are missing'),
  ('damaged_or_defective', 'The product arrived broken or damaged, or does not work'),
  ('poor_quality', 'The product works but its quality is lower than described or expected'),
  ('seller_communication', 'Hard to reach the seller or store, no answer, or unhelpful support'),
  ('refund_or_return', 'Asks for, or struggles to get, a refund, return, exchange or cancellation'),
  ('price_or_value', 'Complains that the price, fees or value for money is bad; positive price remarks are praise'),
  ('praise', 'Positive feedback, including a grade such as 10 or nota 10, fast delivery, good product'),
  ('other', 'Use only when no other label fits, for example a neutral, unclear or very short comment')) v
WHERE t.label = v.label;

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
WHERE text_en_redacted IS NOT NULL AND enriched_at IS NULL;

-- An empty label set means nothing fitted: that is 'other'.
UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = ARRAY_CONSTRUCT('other')
WHERE enriched_at IS NOT NULL AND ARRAY_SIZE(complaint_types) = 0;

ALTER SESSION UNSET QUERY_TAG;

SELECT b.market_code, COUNT(*) AS enriched
FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e JOIN KOMPASS_DB.REVIEWS.REVIEWS_BASE b USING (review_id, order_id)
WHERE e.enriched_at IS NOT NULL GROUP BY 1 ORDER BY 2 DESC;
SELECT f.value::VARCHAR AS complaint_type, COUNT(*) AS reviews
FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e, LATERAL FLATTEN(e.complaint_types) f
GROUP BY 1 ORDER BY 2 DESC;
