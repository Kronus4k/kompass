-- SERVE.REVIEW_FACTS again (replaces file 005's version), with two changes:
--   sample_weight: AI enrichment covers a stratified sample (file 011), so a rate across
--     markets weights each analysed review by text reviews / analysed reviews of its market.
--     Within one market every weight is equal, so per-market rates are plain ratios.
--   sentiment: from the review score (4-5 positive, 3 neutral, 1-2 negative), for every review.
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
  CASE WHEN b.review_score >= 4 THEN 'positive' WHEN b.review_score = 3 THEN 'neutral'
       ELSE 'negative' END AS sentiment,
  IFF(e.enriched_at IS NOT NULL,
      COUNT_IF(b.has_text) OVER (PARTITION BY b.market_code)
        / NULLIF(COUNT_IF(e.enriched_at IS NOT NULL) OVER (PARTITION BY b.market_code), 0),
      NULL) AS sample_weight,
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

SELECT market_code, COUNT(*) AS reviews, COUNT_IF(has_text) AS with_text, COUNT_IF(is_enriched) AS enriched,
       ROUND(MAX(sample_weight), 3) AS sample_weight
FROM KOMPASS_DB.SERVE.REVIEW_FACTS GROUP BY 1 ORDER BY 1;

-- SV_REVIEWS again (replaces file 007's version): complaint metrics are weighted shares, since
-- enrichment is a stratified sample (file 011). Counts of analysed reviews stay for context.
-- SV_REVIEWS: semantic view over SERVE.REVIEW_FACTS for Cortex Analyst (the agent's numbers tool).
-- Rates are ratios of weighted sums over analysed reviews, never averages of rates.
-- Complaint metrics count enriched reviews only (reviews with text); review_count counts all.
-- Months are order months from Slussen Gold (review dates are unshifted Olist dates: not used).
-- Retention, GMV and orders stay in Slussen's ECOM_DB.GOLD.SV_COMMERCIAL; the agent uses both.
CREATE OR REPLACE SEMANTIC VIEW KOMPASS_DB.SERVE.SV_REVIEWS

  TABLES (
    reviews AS KOMPASS_DB.SERVE.REVIEW_FACTS
      PRIMARY KEY (review_key)
      WITH SYNONYMS ('customer reviews', 'feedback')
      COMMENT = 'One row per customer review with its order context and AI complaint labels'
  )

  DIMENSIONS (
    reviews.market AS market_code
      WITH SYNONYMS ('market', 'region', 'market code')
      COMMENT = 'Market at order time, for example NORTE or SUDESTE',
    reviews.product_category AS category
      WITH SYNONYMS ('category')
      COMMENT = 'Main product category of the reviewed order by item value',
    reviews.order_month_start AS order_month
      WITH SYNONYMS ('month')
      COMMENT = 'First day of the month of the reviewed order',
    reviews.score AS review_score
      WITH SYNONYMS ('stars', 'rating')
      COMMENT = 'Review score from 1 (worst) to 5 (best)',
    reviews.review_sentiment AS sentiment
      COMMENT = 'positive for scores 4-5, neutral for 3, negative for 1-2',
    reviews.first_order AS is_first_order
      COMMENT = 'TRUE when the reviewed order was the customer''s first order',
    reviews.arrived_late AS delivered_late
      COMMENT = 'TRUE when the order was delivered after the estimated delivery date'
  )

  METRICS (
    reviews.review_count AS COUNT(reviews.review_key)
      WITH SYNONYMS ('number of reviews')
      COMMENT = 'All reviews, with or without text',
    reviews.reviews_with_text AS SUM(IFF(reviews.has_text, 1, 0))
      COMMENT = 'Reviews with a written comment',
    reviews.analysed_reviews AS SUM(IFF(reviews.is_enriched, 1, 0))
      COMMENT = 'Reviews with text in the AI-analysed stratified sample (up to 1,200 per market)',
    reviews.average_score AS AVG(reviews.review_score)
      WITH SYNONYMS ('average rating')
      COMMENT = 'Average review score over all reviews',
    reviews.low_score_rate AS SUM(IFF(reviews.review_score <= 2, 1, 0)) / NULLIF(COUNT(reviews.review_key), 0)
      COMMENT = 'Share of reviews scored 1 or 2, over all reviews',
    reviews.complaint_rate AS SUM(IFF(reviews.has_complaint, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      WITH SYNONYMS ('share of complaints')
      COMMENT = 'Share of reviews with text that contain a complaint (weighted sample estimate)',
    reviews.late_delivery_share AS SUM(IFF(reviews.is_late_delivery, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text that complain about late delivery',
    reviews.not_delivered_share AS SUM(IFF(reviews.is_not_delivered, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text saying the order never arrived',
    reviews.wrong_item_share AS SUM(IFF(reviews.is_wrong_item, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text about receiving the wrong product',
    reviews.missing_items_share AS SUM(IFF(reviews.is_missing_items, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text about items missing from the delivery',
    reviews.damaged_share AS SUM(IFF(reviews.is_damaged_or_defective, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text about damaged or defective products',
    reviews.quality_share AS SUM(IFF(reviews.is_poor_quality, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text about poor product quality',
    reviews.seller_communication_share AS SUM(IFF(reviews.is_seller_communication, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text about poor seller communication',
    reviews.refund_share AS SUM(IFF(reviews.is_refund_or_return, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text about refunds, returns or cancellations',
    reviews.price_share AS SUM(IFF(reviews.is_price_or_value, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text complaining about price or value',
    reviews.praise_share AS SUM(IFF(reviews.is_praise, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviews with text that praise the purchase',
    reviews.complainer_repeat_rate AS SUM(IFF(reviews.has_complaint AND reviews.has_later_order, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.has_complaint, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviewers who complained and ordered again afterwards (weighted sample estimate)',
    reviews.non_complainer_repeat_rate AS SUM(IFF(reviews.is_enriched AND NOT reviews.has_complaint AND reviews.has_later_order, reviews.sample_weight, 0)) / NULLIF(SUM(IFF(reviews.is_enriched AND NOT reviews.has_complaint, reviews.sample_weight, 0)), 0)
      COMMENT = 'Share of reviewers with text and no complaint who ordered again afterwards',
    reviews.repeat_purchase_rate AS SUM(IFF(reviews.has_later_order, 1, 0)) / NULLIF(COUNT(reviews.review_key), 0)
      WITH SYNONYMS ('came back rate')
      COMMENT = 'Share of all reviewed orders after which the same customer ordered again'
  )

  COMMENT = 'Customer reviews: scores, AI complaint types and whether reviewers bought again'

  AI_SQL_GENERATION 'Complaint rates and complaint-type shares come from an AI-analysed stratified sample of reviews with text: always use the weighted share metrics (complaint_rate, late_delivery_share and so on), never count rows yourself. To link complaints to churn compare complainer_repeat_rate with non_complainer_repeat_rate. Without a market in the question, answer for all markets the user can see. Round rates to 2 decimals as percentages.'

  AI_VERIFIED_QUERIES (
    complaint_rate_by_market AS (
      QUESTION 'What is the complaint rate in each market?'
      VERIFIED_AT 1795824000
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT r.market_code,
                  SUM(IFF(r.has_complaint, r.sample_weight, 0)) / NULLIF(SUM(IFF(r.is_enriched, r.sample_weight, 0)), 0) AS complaint_rate,
                  SUM(IFF(r.is_enriched, 1, 0)) AS analysed_reviews
           FROM reviews AS r
           GROUP BY r.market_code
           ORDER BY complaint_rate DESC'
    ),
    repeat_rate_complaint_vs_not AS (
      QUESTION 'Do customers who complain buy again less often than those who do not?'
      VERIFIED_AT 1795824000
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT SUM(IFF(r.has_complaint AND r.has_later_order, r.sample_weight, 0)) / NULLIF(SUM(IFF(r.has_complaint, r.sample_weight, 0)), 0) AS complainer_repeat_rate,
                  SUM(IFF(NOT r.has_complaint AND r.has_later_order, r.sample_weight, 0)) / NULLIF(SUM(IFF(NOT r.has_complaint, r.sample_weight, 0)), 0) AS non_complainer_repeat_rate
           FROM reviews AS r
           WHERE r.is_enriched'
    ),
    top_complaint_types AS (
      QUESTION 'What are the most common complaint types?'
      VERIFIED_AT 1795824000
      ONBOARDING_QUESTION FALSE
      SQL 'SELECT SUM(IFF(r.is_late_delivery, r.sample_weight, 0)) / NULLIF(SUM(IFF(r.is_enriched, r.sample_weight, 0)), 0) AS late_delivery_share,
                  SUM(IFF(r.is_not_delivered, r.sample_weight, 0)) / NULLIF(SUM(IFF(r.is_enriched, r.sample_weight, 0)), 0) AS not_delivered_share,
                  SUM(IFF(r.is_wrong_item, r.sample_weight, 0)) / NULLIF(SUM(IFF(r.is_enriched, r.sample_weight, 0)), 0) AS wrong_item_share,
                  SUM(IFF(r.is_missing_items, r.sample_weight, 0)) / NULLIF(SUM(IFF(r.is_enriched, r.sample_weight, 0)), 0) AS missing_items_share,
                  SUM(IFF(r.is_damaged_or_defective, r.sample_weight, 0)) / NULLIF(SUM(IFF(r.is_enriched, r.sample_weight, 0)), 0) AS damaged_share,
                  SUM(IFF(r.is_poor_quality, r.sample_weight, 0)) / NULLIF(SUM(IFF(r.is_enriched, r.sample_weight, 0)), 0) AS quality_share
           FROM reviews AS r'
    )
  );

DESCRIBE SEMANTIC VIEW KOMPASS_DB.SERVE.SV_REVIEWS;
