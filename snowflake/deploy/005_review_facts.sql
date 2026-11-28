-- SERVE.REVIEW_FACTS: one row per review, what people and agents may read.
-- Redacted English text only; the Portuguese original and the unredacted translation stay in
-- REVIEWS. One boolean per complaint type keeps metrics simple (SUM(IFF(flag, 1, 0))).
-- A view runs with its owner's rights on REVIEWS, so readers need SELECT on this view only;
-- RAP_MARKET is attached to it (market_code) before any analyst gets that grant.
CREATE OR REPLACE VIEW KOMPASS_DB.SERVE.REVIEW_FACTS
  COMMENT = 'One row per review with order context and AI enrichment; redacted English text only'
AS
SELECT
  b.review_id,
  b.order_id,
  b.review_id || '|' || b.order_id AS review_key,
  b.market_code,
  b.category,
  b.order_date_local,
  b.order_month,
  b.review_score,
  b.has_text,
  e.enriched_at IS NOT NULL AS is_enriched,
  e.text_en_redacted AS review_text,
  e.complaint_types,
  e.sentiment,
  ARRAY_CONTAINS('late_delivery'::VARIANT, e.complaint_types) AS is_late_delivery,
  ARRAY_CONTAINS('not_delivered'::VARIANT, e.complaint_types) AS is_not_delivered,
  ARRAY_CONTAINS('wrong_item'::VARIANT, e.complaint_types) AS is_wrong_item,
  ARRAY_CONTAINS('missing_items'::VARIANT, e.complaint_types) AS is_missing_items,
  ARRAY_CONTAINS('damaged_or_defective'::VARIANT, e.complaint_types) AS is_damaged_or_defective,
  ARRAY_CONTAINS('poor_quality'::VARIANT, e.complaint_types) AS is_poor_quality,
  ARRAY_CONTAINS('seller_communication'::VARIANT, e.complaint_types) AS is_seller_communication,
  ARRAY_CONTAINS('refund_or_return'::VARIANT, e.complaint_types) AS is_refund_or_return,
  ARRAY_CONTAINS('price_or_value'::VARIANT, e.complaint_types) AS is_price_or_value,
  ARRAY_CONTAINS('praise'::VARIANT, e.complaint_types) AS is_praise,
  -- Any complaint label at all (praise and other are not complaints).
  COALESCE(ARRAYS_OVERLAP(e.complaint_types, ARRAY_CONSTRUCT(
    'late_delivery', 'not_delivered', 'wrong_item', 'missing_items', 'damaged_or_defective',
    'poor_quality', 'seller_communication', 'refund_or_return', 'price_or_value')), FALSE) AS has_complaint,
  b.delivered_late,
  b.is_gmv_order,
  b.has_later_order,
  b.customer_order_number = 1 AS is_first_order
FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE b
LEFT JOIN KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED e
  ON e.review_id = b.review_id AND e.order_id = b.order_id;

SELECT COUNT(*) AS reviews, COUNT_IF(is_enriched) AS enriched, COUNT_IF(has_complaint) AS with_complaint
FROM KOMPASS_DB.SERVE.REVIEW_FACTS;
