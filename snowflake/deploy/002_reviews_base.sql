-- REVIEWS_BASE: one row per review (review_id + order_id, the contract key), joined to the
-- Gold order it belongs to. Built once with CREATE TABLE AS: the Olist reviews are a one-off
-- backfill, and a plain table keeps the paid AI steps that read it from ever re-running.
-- Dates come from the Gold order (order_date_local), never from the review: Slussen shifts
-- Olist history forward in Silver, Bronze review dates are unshifted, so mixing them misleads.
-- Category: the order's main category by item value (ties broken by name, so it is stable).
CREATE TABLE IF NOT EXISTS KOMPASS_DB.REVIEWS.REVIEWS_BASE
  COMMENT = 'One row per review (review_id + order_id) with its Gold order context; built once'
AS
WITH reviews AS (
  SELECT
    review_id,
    order_id,
    review_score,
    NULLIF(TRIM(review_comment_title), '') AS title_pt,
    NULLIF(TRIM(review_comment_message), '') AS message_pt
  FROM ECOM_DB.BRONZE.OLIST_ORDER_REVIEWS
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY review_id, order_id
    ORDER BY review_answer_timestamp DESC, _loaded_at DESC, _file_row_number DESC) = 1
),
orders AS (
  SELECT
    order_id,
    order_date_local,
    market_code,
    customer_unique_id,
    order_status,
    is_gmv_order,
    customer_order_number,
    order_delivered_customer_ts::DATE > order_estimated_delivery_date AS delivered_late,
    LEAD(order_purchase_ts) OVER (
      PARTITION BY customer_unique_id ORDER BY order_purchase_ts, order_id) IS NOT NULL AS has_later_order
  FROM ECOM_DB.GOLD.FCT_ORDERS
),
main_category AS (
  SELECT i.order_id, p.category
  FROM ECOM_DB.GOLD.FCT_ORDER_ITEMS i
  JOIN ECOM_DB.GOLD.DIM_PRODUCT p ON p.product_id = i.product_id
  GROUP BY i.order_id, p.category
  QUALIFY ROW_NUMBER() OVER (PARTITION BY i.order_id ORDER BY SUM(i.item_value) DESC, p.category) = 1
)
SELECT
  r.review_id,
  r.order_id,
  r.review_score,
  r.title_pt,
  r.message_pt,
  NULLIF(ARRAY_TO_STRING(ARRAY_CONSTRUCT_COMPACT(r.title_pt, r.message_pt), '. '), '') AS text_pt,
  (r.title_pt IS NOT NULL OR r.message_pt IS NOT NULL) AS has_text,
  o.order_date_local,
  DATE_TRUNC('month', o.order_date_local)::DATE AS order_month,
  o.market_code,
  COALESCE(c.category, 'unknown') AS category,
  o.customer_unique_id,
  o.order_status,
  o.is_gmv_order,
  o.customer_order_number,
  COALESCE(o.delivered_late, FALSE) AS delivered_late,
  o.has_later_order
FROM reviews r
JOIN orders o ON o.order_id = r.order_id
LEFT JOIN main_category c ON c.order_id = r.order_id;

-- Checks: key is unique; reviews whose order is not in Gold (dropped by the join);
-- row and text counts, by market.
SELECT COUNT(*) AS reviews, COUNT(DISTINCT review_id || '|' || order_id) AS distinct_keys,
       COUNT_IF(has_text) AS with_text, COUNT(DISTINCT market_code) AS markets
FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE;
SELECT market_code, COUNT(*) AS reviews, COUNT_IF(has_text) AS with_text,
       ROUND(AVG(review_score), 2) AS avg_score
FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE GROUP BY market_code ORDER BY reviews DESC;
SELECT (SELECT COUNT(DISTINCT review_id || '|' || order_id) FROM ECOM_DB.BRONZE.OLIST_ORDER_REVIEWS)
     - (SELECT COUNT(*) FROM KOMPASS_DB.REVIEWS.REVIEWS_BASE) AS reviews_without_gold_order;
