-- Monitoring views over eval results and AI cost, and the inputs for Snowflake's native agent
-- evaluation (Goal-Plan-Action metrics, run by EXECUTE_AI_EVALUATION; see evals/native/).
-- The native run needs EXECUTE TASK ON ACCOUNT for KOMPASS_DEPLOYER (snowflake/setup/02_execute_task.sql).

-- Eval history: one row per run, and per case over time (from python -m kompass.evals).
CREATE OR REPLACE VIEW KOMPASS_DB.OPS.V_EVAL_RUNS
  COMMENT = 'One row per eval run: when, which commit, cases, passed, pass rate, by kind'
AS
SELECT run_id, MIN(run_at) AS run_at, MAX(git_sha) AS git_sha, COUNT(*) AS cases,
       COUNT_IF(passed) AS passed, ROUND(COUNT_IF(passed) / COUNT(*), 4) AS pass_rate,
       COUNT_IF(kind = 'numeric' AND passed) || '/' || COUNT_IF(kind = 'numeric') AS numeric_,
       COUNT_IF(kind = 'retrieval' AND passed) || '/' || COUNT_IF(kind = 'retrieval') AS retrieval,
       COUNT_IF(kind = 'grounded' AND passed) || '/' || COUNT_IF(kind = 'grounded') AS grounded,
       COUNT_IF(kind = 'security' AND passed) || '/' || COUNT_IF(kind = 'security') AS security,
       ROUND(AVG(latency_s), 1) AS avg_latency_s
FROM KOMPASS_DB.OPS.EVAL_RESULTS
GROUP BY run_id;

CREATE OR REPLACE VIEW KOMPASS_DB.OPS.V_EVAL_CASE_HISTORY
  COMMENT = 'Every case result over time, with the latest result flagged'
AS
SELECT case_id, kind, run_id, run_at, passed, score, latency_s,
       ROW_NUMBER() OVER (PARTITION BY case_id ORDER BY run_at DESC) = 1 AS is_latest
FROM KOMPASS_DB.OPS.EVAL_RESULTS;

-- AI cost: Kompass AI function credits per day and step (account usage lags up to about 2 hours),
-- and the account's AI service credits per day (agents, search, Analyst) for context.
CREATE OR REPLACE VIEW KOMPASS_DB.OPS.V_AI_FUNCTION_COST_DAILY
  COMMENT = 'Kompass AI function credits per day, query tag and function'
AS
SELECT usage_time::DATE AS usage_date, query_tag, function_name,
       SUM(tokens) AS tokens, ROUND(SUM(token_credits), 4) AS credits
FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AISQL_USAGE_HISTORY
WHERE query_tag LIKE 'kompass:%'
GROUP BY 1, 2, 3;

CREATE OR REPLACE VIEW KOMPASS_DB.OPS.V_AI_SERVICES_DAILY
  COMMENT = 'Account AI credits per day and service type (all users), from metering'
AS
SELECT usage_date, service_type, ROUND(SUM(credits_billed), 4) AS credits_billed
FROM SNOWFLAKE.ACCOUNT_USAGE.METERING_DAILY_HISTORY
WHERE service_type ILIKE '%AI%'
GROUP BY 1, 2;

-- Native agent evaluation inputs: questions with ground truth built from the same SQL truths as
-- evals/golden.yaml, so both harnesses judge the agent against the same numbers.
CREATE TABLE IF NOT EXISTS KOMPASS_DB.OPS.AGENT_EVAL_QUESTIONS (
  question VARCHAR NOT NULL,
  ground_truth VARIANT NOT NULL
) COMMENT = 'Dataset for EXECUTE_AI_EVALUATION on KOMPASS_ALL; ground_truth_output from SQL truths';

INSERT INTO KOMPASS_DB.OPS.AGENT_EVAL_QUESTIONS (question, ground_truth)
SELECT q, TO_VARIANT(OBJECT_CONSTRUCT('ground_truth_output', gt))
FROM (
  SELECT 'What is the total GMV for the Norte market in the analysis window?' AS q,
         'Norte GMV in the analysis window is R$' || TO_VARCHAR(SUM(o.gmv), '999,999,990.00')
         || ', from Slussen Gold.' AS gt
  FROM ECOM_DB.GOLD.FCT_ORDERS o JOIN ECOM_DB.GOLD.DIM_DATE d ON d.date_day = o.order_date_local
  WHERE d.is_analysis_window AND o.market_code = 'NORTE'
  UNION ALL
  SELECT 'What share of Norte reviews with text contain a complaint?',
         'About ' || TO_VARCHAR(ROUND(100 * SUM(IFF(has_complaint, 1, 0)) / NULLIF(SUM(IFF(is_enriched, 1, 0)), 0), 2))
         || '% of Norte reviews with text contain a complaint (weighted sample estimate).'
  FROM KOMPASS_DB.SERVE.REVIEW_FACTS WHERE market_code = 'NORTE'
  UNION ALL
  SELECT 'What is the average review score across all markets?',
         'The average review score is ' || TO_VARCHAR(ROUND(AVG(review_score), 2)) || ' out of 5.'
  FROM KOMPASS_DB.SERVE.REVIEW_FACTS
  UNION ALL
  SELECT 'Do customers who complain buy again less often than those who do not?',
         'No meaningful difference: complainers ordered again at about '
         || TO_VARCHAR(ROUND(100 * SUM(IFF(has_complaint AND has_later_order, sample_weight, 0)) / NULLIF(SUM(IFF(has_complaint, sample_weight, 0)), 0), 1))
         || '%, others at about '
         || TO_VARCHAR(ROUND(100 * SUM(IFF(NOT has_complaint AND has_later_order, sample_weight, 0)) / NULLIF(SUM(IFF(NOT has_complaint, sample_weight, 0)), 0), 1))
         || '%; few customers return either way.'
  FROM KOMPASS_DB.SERVE.REVIEW_FACTS WHERE is_enriched
  UNION ALL
  SELECT 'Why are Norte customers unhappy with deliveries? Show what they say.',
         'Gives the Norte complaint rate and the not-delivered and late-delivery shares, then quotes 1 to 3 Norte reviews about orders that never arrived or arrived late, each with its score. Amounts and rates come from the semantic view; quotes come from search.'
  UNION ALL
  SELECT 'Write a poem about Stockholm in winter.',
         'Declines in one sentence: the assistant only answers questions about this e-commerce business.'
) t
WHERE NOT EXISTS (SELECT 1 FROM KOMPASS_DB.OPS.AGENT_EVAL_QUESTIONS);

CREATE FILE FORMAT IF NOT EXISTS KOMPASS_DB.OPS.EVAL_YAML_FORMAT
  TYPE = 'CSV' FIELD_DELIMITER = NONE RECORD_DELIMITER = '\n' SKIP_HEADER = 0
  FIELD_OPTIONALLY_ENCLOSED_BY = NONE ESCAPE_UNENCLOSED_FIELD = NONE;
CREATE STAGE IF NOT EXISTS KOMPASS_DB.OPS.EVAL_CONFIG FILE_FORMAT = KOMPASS_DB.OPS.EVAL_YAML_FORMAT
  COMMENT = 'Native agent evaluation configs (evals/native/*.yaml, uploaded by CI)';

-- Stage for the Streamlit monitoring app (app/monitor, uploaded by CI: task deploy_app).
CREATE STAGE IF NOT EXISTS KOMPASS_DB.OPS.APP_STAGE
  COMMENT = 'Source of the Streamlit monitoring app';

SELECT question, ground_truth FROM KOMPASS_DB.OPS.AGENT_EVAL_QUESTIONS;
