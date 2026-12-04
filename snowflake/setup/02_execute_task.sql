-- One account privilege that unlocks two Kompass features. Run once as ACCOUNTADMIN, Run All.
--   1. The daily incremental enrichment task (REVIEWS.ENRICH_NEW_REVIEWS_DAILY) can be resumed.
--   2. Snowflake's native agent evaluation (EXECUTE_AI_EVALUATION) can run: it schedules
--      serverless jobs, which needs EXECUTE TASK.
-- It does not let KOMPASS_DEPLOYER read or change anything new: it only lets it run tasks it owns.
USE ROLE ACCOUNTADMIN;
GRANT EXECUTE TASK ON ACCOUNT TO ROLE KOMPASS_DEPLOYER;

-- Optional: start the daily enrichment (at most 200 reviews and 0.5 AI credits a day).
-- ALTER TASK KOMPASS_DB.REVIEWS.ENRICH_NEW_REVIEWS_DAILY RESUME;

SHOW GRANTS TO ROLE KOMPASS_DEPLOYER;
