-- Full enrichment run: every review with text that the sample did not cover, batch 'full'.
-- Cost gate first: the sample's measured AI credits (account usage) are scaled to the rows
-- left. The run stops if the sample's usage is not visible yet (it lags up to about 2 hours)
-- or if the projection is above the ceiling. Raise the ceiling only by changing this file
-- before it is applied, with the decision logged (docs/decisions.md).
ALTER SESSION SET AI_SQL_ERROR_HANDLING_USE_FAIL_ON_ERROR = FALSE;

EXECUTE IMMEDIATE $$
DECLARE
  ceiling_credits FLOAT DEFAULT 5;
  sample_credits FLOAT;
  sample_rows INTEGER;
  rows_left INTEGER;
  projected FLOAT;
  not_measured EXCEPTION (-20001, 'Sample AI usage not visible in account usage yet; rerun later');
  over_ceiling EXCEPTION (-20002, 'Projected AI credits for the full run are above the ceiling');
BEGIN
  SELECT COALESCE(SUM(token_credits), 0) INTO :sample_credits
  FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AISQL_USAGE_HISTORY
  WHERE query_tag = 'kompass:enrich:sample';
  SELECT COUNT(*) INTO :sample_rows
  FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED WHERE batch = 'sample' AND enriched_at IS NOT NULL;
  SELECT COUNT(*) INTO :rows_left
  FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b
  WHERE b.has_text AND NOT EXISTS (
    SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
    WHERE e.review_id = b.review_id AND e.order_id = b.order_id);
  IF (sample_credits = 0 OR sample_rows = 0) THEN
    RAISE not_measured;
  END IF;
  projected := sample_credits / sample_rows * rows_left;
  IF (projected > ceiling_credits) THEN
    RAISE over_ceiling;
  END IF;
  RETURN 'Cost gate passed: projected ' || ROUND(projected, 2) || ' credits for ' || rows_left
         || ' reviews (ceiling ' || ceiling_credits || ')';
END;
$$;

ALTER SESSION SET QUERY_TAG = 'kompass:enrich:full';

INSERT INTO KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED (review_id, order_id, batch, text_en, translated_at)
SELECT b.review_id, b.order_id, 'full', AI_TRANSLATE(b.text_pt, 'pt', 'en'), SYSDATE()
FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b
WHERE b.has_text
  AND NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
                  WHERE e.review_id = b.review_id AND e.order_id = b.order_id);

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET text_en_redacted = AI_REDACT(text_en)
WHERE batch = 'full' AND text_en IS NOT NULL AND text_en_redacted IS NULL;

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = AI_CLASSIFY(
      text_en_redacted,
      [
        {'label': 'late_delivery', 'description': 'Order arrived after the promised date, or delivery took too long'},
        {'label': 'not_delivered', 'description': 'Order never arrived, or the customer is still waiting for it'},
        {'label': 'wrong_item', 'description': 'Received a different product, colour, size or quantity than ordered'},
        {'label': 'missing_items', 'description': 'Only part of the order arrived; items missing from the delivery'},
        {'label': 'damaged_or_defective', 'description': 'Product arrived broken or damaged, or does not work'},
        {'label': 'poor_quality', 'description': 'Product works but its quality is lower than described or expected'},
        {'label': 'seller_communication', 'description': 'Hard to reach the seller or store, or no useful answer'},
        {'label': 'refund_or_return', 'description': 'Asking for, or struggling to get, a refund, return, exchange or cancellation'},
        {'label': 'price_or_value', 'description': 'Complaint about price, fees or value for money'},
        {'label': 'praise', 'description': 'Positive feedback: satisfied, fast delivery, good product, would buy again'},
        {'label': 'other', 'description': 'None of the other labels fit'}
      ],
      {'task_description': 'Classify an e-commerce customer review by every problem or praise it mentions',
       'output_mode': 'multi'}
    ):labels::ARRAY,
    sentiment_raw = AI_SENTIMENT(text_en_redacted),
    enriched_at = SYSDATE()
WHERE batch = 'full' AND text_en_redacted IS NOT NULL AND enriched_at IS NULL;

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET sentiment = sentiment_raw:categories[0]:sentiment::VARCHAR
WHERE batch = 'full' AND sentiment IS NULL AND sentiment_raw IS NOT NULL;

ALTER SESSION UNSET QUERY_TAG;

SELECT batch, COUNT(*) AS rows_, COUNT(text_en) AS translated, COUNT(text_en_redacted) AS redacted,
       COUNT(complaint_types) AS classified, COUNT(sentiment) AS sentiment_scored
FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED GROUP BY batch ORDER BY batch;
