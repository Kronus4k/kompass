-- DOCS: Slussen's own documentation as searchable chunks, for an ops assistant that answers
-- "why was this batch rejected?" or "how do I restart the pipeline?" from the platform's docs.
-- Filled by CI (Actions -> Snowflake -> load_docs, src/kompass/load_docs.py), which checks out the
-- public Slussen repo and reloads its contracts and markdown docs in full; the search service
-- over it is file 017.
CREATE SCHEMA IF NOT EXISTS KOMPASS_DB.DOCS WITH MANAGED ACCESS
  COMMENT = 'Slussen documentation (data contracts, README, docs/*.md) as chunks for Cortex Search';

CREATE TABLE IF NOT EXISTS KOMPASS_DB.DOCS.DOC_CHUNKS (
  chunk_id VARCHAR NOT NULL PRIMARY KEY,
  source_repo VARCHAR NOT NULL,
  source_path VARCHAR NOT NULL,
  heading VARCHAR,
  chunk_text VARCHAR NOT NULL,
  git_sha VARCHAR,
  loaded_at TIMESTAMP_NTZ NOT NULL DEFAULT SYSDATE()
) COMMENT = 'One row per documentation chunk; reloaded in full per source_repo by load_docs';
