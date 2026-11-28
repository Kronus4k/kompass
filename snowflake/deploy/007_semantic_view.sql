-- SV_REVIEWS: semantic view over SERVE.REVIEW_FACTS for Cortex Analyst (the agent's numbers tool).
-- Rates are ratios of sums over enriched reviews, never averages of rates.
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
      COMMENT = 'Overall sentiment of the review text: positive, negative, neutral or mixed',
    reviews.first_order AS is_first_order
      COMMENT = 'TRUE when the reviewed order was the customer''s first order',
    reviews.arrived_late AS delivered_late
      COMMENT = 'TRUE when the order was delivered after the estimated delivery date'
  )

  METRICS (
    reviews.review_count AS COUNT(reviews.review_key)
      WITH SYNONYMS ('number of reviews')
      COMMENT = 'All reviews, with or without text',
    reviews.reviews_with_text AS SUM(IFF(reviews.is_enriched, 1, 0))
      COMMENT = 'Reviews with a written comment that were enriched by AI',
    reviews.average_score AS AVG(reviews.review_score)
      WITH SYNONYMS ('average rating')
      COMMENT = 'Average review score',
    reviews.low_score_rate AS SUM(IFF(reviews.review_score <= 2, 1, 0)) / NULLIF(COUNT(reviews.review_key), 0)
      COMMENT = 'Share of reviews scored 1 or 2',
    reviews.complaint_review_count AS SUM(IFF(reviews.has_complaint, 1, 0))
      COMMENT = 'Reviews with at least one complaint label',
    reviews.complaint_rate AS SUM(IFF(reviews.has_complaint, 1, 0)) / NULLIF(SUM(IFF(reviews.is_enriched, 1, 0)), 0)
      WITH SYNONYMS ('share of complaints')
      COMMENT = 'Reviews with a complaint divided by reviews with text',
    reviews.late_delivery_complaints AS SUM(IFF(reviews.is_late_delivery, 1, 0))
      COMMENT = 'Reviews complaining about late delivery',
    reviews.not_delivered_complaints AS SUM(IFF(reviews.is_not_delivered, 1, 0))
      COMMENT = 'Reviews saying the order never arrived',
    reviews.wrong_item_complaints AS SUM(IFF(reviews.is_wrong_item, 1, 0))
      COMMENT = 'Reviews about receiving the wrong product',
    reviews.missing_items_complaints AS SUM(IFF(reviews.is_missing_items, 1, 0))
      COMMENT = 'Reviews about items missing from the delivery',
    reviews.damaged_complaints AS SUM(IFF(reviews.is_damaged_or_defective, 1, 0))
      COMMENT = 'Reviews about damaged or defective products',
    reviews.quality_complaints AS SUM(IFF(reviews.is_poor_quality, 1, 0))
      COMMENT = 'Reviews about poor product quality',
    reviews.seller_communication_complaints AS SUM(IFF(reviews.is_seller_communication, 1, 0))
      COMMENT = 'Reviews about poor seller or store communication',
    reviews.refund_complaints AS SUM(IFF(reviews.is_refund_or_return, 1, 0))
      COMMENT = 'Reviews about refunds, returns, exchanges or cancellations',
    reviews.price_complaints AS SUM(IFF(reviews.is_price_or_value, 1, 0))
      COMMENT = 'Reviews about price or value for money',
    reviews.praise_count AS SUM(IFF(reviews.is_praise, 1, 0))
      COMMENT = 'Reviews with praise',
    reviews.repeat_purchase_rate AS SUM(IFF(reviews.has_later_order, 1, 0)) / NULLIF(COUNT(reviews.review_key), 0)
      WITH SYNONYMS ('came back rate')
      COMMENT = 'Share of reviewed orders after which the same customer ordered again'
  )

  COMMENT = 'Customer reviews: scores, AI complaint types and whether reviewers bought again'

  AI_SQL_GENERATION 'Use complaint_rate and the per-type complaint counts only over reviews with text (is_enriched). To compare complaint types, divide each count by reviews_with_text. repeat_purchase_rate measures whether the reviewer ordered again, so it shows whether a complaint is linked to churn. Without a market in the question, answer for all markets the user can see. Round rates to 2 decimals as percentages.'

  AI_VERIFIED_QUERIES (
    complaint_rate_by_market AS (
      QUESTION 'What is the complaint rate in each market?'
      VERIFIED_AT 1795824000
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT r.market_code,
                  SUM(IFF(r.has_complaint, 1, 0)) / NULLIF(SUM(IFF(r.is_enriched, 1, 0)), 0) AS complaint_rate,
                  SUM(IFF(r.is_enriched, 1, 0)) AS reviews_with_text
           FROM reviews AS r
           GROUP BY r.market_code
           ORDER BY complaint_rate DESC'
    ),
    repeat_rate_complaint_vs_not AS (
      QUESTION 'Do customers who complain buy again less often than those who do not?'
      VERIFIED_AT 1795824000
      ONBOARDING_QUESTION TRUE
      SQL 'SELECT r.has_complaint,
                  SUM(IFF(r.has_later_order, 1, 0)) / NULLIF(COUNT(r.review_key), 0) AS repeat_purchase_rate,
                  COUNT(r.review_key) AS reviews
           FROM reviews AS r
           WHERE r.is_enriched
           GROUP BY r.has_complaint'
    ),
    late_delivery_share_by_market AS (
      QUESTION 'Which market has the highest share of late delivery complaints?'
      VERIFIED_AT 1795824000
      ONBOARDING_QUESTION FALSE
      SQL 'SELECT r.market_code,
                  SUM(IFF(r.is_late_delivery, 1, 0)) / NULLIF(SUM(IFF(r.is_enriched, 1, 0)), 0) AS late_delivery_share
           FROM reviews AS r
           GROUP BY r.market_code
           ORDER BY late_delivery_share DESC'
    )
  );

DESCRIBE SEMANTIC VIEW KOMPASS_DB.SERVE.SV_REVIEWS;
