-- Review embeddings for the pgvector comparison (docs/pgvector_vs_cortex_search.md).
-- Same model family as the review search services (snowflake-arctic-embed-m-v1.5, 768 dims) and
-- the same rows they index (analysed reviews plus the planted test review), so the comparison is
-- about the index and the ranking, not the model. Built once; tagged for the cost report.
ALTER SESSION SET QUERY_TAG = 'kompass:embed:pgvector';

CREATE TABLE IF NOT EXISTS KOMPASS_DB.SERVE.REVIEW_EMBEDDINGS
  COMMENT = 'Embeddings of the indexed review texts (arctic-embed-m-v1.5, 768) for the pgvector comparison'
AS
SELECT review_key, market_code, complaint_types, review_text,
       AI_EMBED('snowflake-arctic-embed-m-v1.5', review_text) AS embedding
FROM (
  SELECT review_key, market_code, complaint_types, review_text
  FROM KOMPASS_DB.SERVE.REVIEW_FACTS
  WHERE is_enriched AND review_text IS NOT NULL
  UNION ALL
  SELECT review_key, market_code, complaint_types, review_text
  FROM KOMPASS_DB.REVIEWS.SYNTHETIC_REVIEWS
);

ALTER SESSION UNSET QUERY_TAG;

SELECT market_code, COUNT(*) AS embedded, COUNT(embedding) AS with_vector
FROM KOMPASS_DB.SERVE.REVIEW_EMBEDDINGS GROUP BY 1 ORDER BY 1;
