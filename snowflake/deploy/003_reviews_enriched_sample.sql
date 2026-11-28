-- REVIEWS_ENRICHED: AI enrichment of reviews that have text, filled in batches.
-- This file runs batch 'sample': 500 reviews picked by hash (stable, spread over markets),
-- so the credit cost can be measured before the full run (KOMPASS_DB.OPS.AI_COST_BY_BATCH).
-- Order of steps, each materialised before the next (so no AI call is ever repeated):
--   1. AI_TRANSLATE  Portuguese -> English (AI_REDACT and AI_CLASSIFY work best on English)
--   2. AI_REDACT     names, emails, phones, addresses -> placeholders such as [NAME]
--   3. AI_CLASSIFY   complaint types (multi-label) and AI_SENTIMENT, on the redacted text
-- Only the redacted English text ever leaves this schema (search index, agent, evals).
-- A row the model cannot process gets NULL instead of failing the batch.
ALTER SESSION SET AI_SQL_ERROR_HANDLING_USE_FAIL_ON_ERROR = FALSE;
ALTER SESSION SET QUERY_TAG = 'kompass:enrich:sample';

CREATE TABLE IF NOT EXISTS KOMPASS_DB.REVIEWS.COMPLAINT_TYPES (
  label VARCHAR NOT NULL PRIMARY KEY,
  description VARCHAR NOT NULL,
  is_complaint BOOLEAN NOT NULL
) COMMENT = 'The complaint taxonomy used by AI_CLASSIFY; the label list in the enrichment files must match';

INSERT INTO KOMPASS_DB.REVIEWS.COMPLAINT_TYPES (label, description, is_complaint)
SELECT column1, column2, column3 FROM VALUES
  ('late_delivery', 'Order arrived after the promised date, or delivery took too long', TRUE),
  ('not_delivered', 'Order never arrived, or the customer is still waiting for it', TRUE),
  ('wrong_item', 'Received a different product, colour, size or quantity than ordered', TRUE),
  ('missing_items', 'Only part of the order arrived; items missing from the delivery', TRUE),
  ('damaged_or_defective', 'Product arrived broken or damaged, or does not work', TRUE),
  ('poor_quality', 'Product works but its quality is lower than described or expected', TRUE),
  ('seller_communication', 'Hard to reach the seller or store, or no useful answer', TRUE),
  ('refund_or_return', 'Asking for, or struggling to get, a refund, return, exchange or cancellation', TRUE),
  ('price_or_value', 'Complaint about price, fees or value for money', TRUE),
  ('praise', 'Positive feedback: satisfied, fast delivery, good product, would buy again', FALSE),
  ('other', 'None of the other labels fit', FALSE)
WHERE NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.COMPLAINT_TYPES);

CREATE TABLE IF NOT EXISTS KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED (
  review_id VARCHAR NOT NULL,
  order_id VARCHAR NOT NULL,
  batch VARCHAR NOT NULL,
  text_en VARCHAR,
  text_en_redacted VARCHAR,
  complaint_types ARRAY,
  sentiment_raw VARIANT,
  sentiment VARCHAR,
  translated_at TIMESTAMP_NTZ,
  enriched_at TIMESTAMP_NTZ,
  CONSTRAINT pk_reviews_enriched PRIMARY KEY (review_id, order_id)
) COMMENT = 'AI enrichment per review with text; text_en (unredacted) never leaves KOMPASS_DB.REVIEWS';

-- 1. Translate the sample.
INSERT INTO KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED (review_id, order_id, batch, text_en, translated_at)
SELECT b.review_id, b.order_id, 'sample', AI_TRANSLATE(b.text_pt, 'pt', 'en'), SYSDATE()
FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b
WHERE b.has_text
  AND NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
                  WHERE e.review_id = b.review_id AND e.order_id = b.order_id)
  -- A rerun after a failed step must not pick a second sample.
  AND NOT EXISTS (SELECT 1 FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED WHERE batch = 'sample')
ORDER BY HASH(b.review_id, b.order_id)
LIMIT 500;

-- 2. Redact.
UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET text_en_redacted = AI_REDACT(text_en)
WHERE batch = 'sample' AND text_en IS NOT NULL AND text_en_redacted IS NULL;

-- 3. Classify and score sentiment on the redacted text.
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
WHERE batch = 'sample' AND text_en_redacted IS NOT NULL AND enriched_at IS NULL;

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET sentiment = sentiment_raw:categories[0]:sentiment::VARCHAR
WHERE batch = 'sample' AND sentiment IS NULL AND sentiment_raw IS NOT NULL;

ALTER SESSION UNSET QUERY_TAG;

-- Checks: completeness of each step, label spread, and a few rows to eyeball.
SELECT COUNT(*) AS rows_, COUNT(text_en) AS translated, COUNT(text_en_redacted) AS redacted,
       COUNT(complaint_types) AS classified, COUNT(sentiment) AS sentiment_scored
FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED WHERE batch = 'sample';
SELECT f.value::VARCHAR AS complaint_type, COUNT(*) AS reviews
FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e, LATERAL FLATTEN(e.complaint_types) f
WHERE e.batch = 'sample' GROUP BY 1 ORDER BY 2 DESC;
SELECT sentiment, COUNT(*) AS reviews FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
WHERE batch = 'sample' GROUP BY 1 ORDER BY 2 DESC;
