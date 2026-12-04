-- Fix the padded amount in the native eval ground truth (019 used TO_VARCHAR with a fixed-width
-- format, which wrote "R$     409,522.85"); the judge should compare against "R$409,522.85".
UPDATE KOMPASS_DB.OPS.AGENT_EVAL_QUESTIONS
SET ground_truth = TO_VARIANT(OBJECT_CONSTRUCT('ground_truth_output',
      REGEXP_REPLACE(ground_truth:ground_truth_output::VARCHAR, 'R\\$\\s+', 'R$')))
WHERE ground_truth:ground_truth_output::VARCHAR LIKE 'Norte GMV%';

SELECT ground_truth:ground_truth_output::VARCHAR AS gmv_truth
FROM KOMPASS_DB.OPS.AGENT_EVAL_QUESTIONS WHERE ground_truth:ground_truth_output::VARCHAR LIKE 'Norte GMV%';
