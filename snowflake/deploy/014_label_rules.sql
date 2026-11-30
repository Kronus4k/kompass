-- Deterministic label rules after AI_CLASSIFY (docs/label_review_v2.md). No AI calls: SQL only.
-- The second independent review (60 rows, v2 descriptions) found three systematic errors that
-- the label definitions themselves rule out:
--   1. not_delivered and late_delivery exclude each other ("never arrived" vs "arrived late"):
--      when both are present, keep not_delivered.
--   2. A short shipment is missing_items, not wrong_item: when both are present, keep missing_items.
--   3. other means "nothing else fits": drop it when another label is present.
-- The AI's own labels stay in complaint_types_ai, so every change can be audited or undone.
ALTER TABLE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED ADD COLUMN IF NOT EXISTS complaint_types_ai ARRAY
  COMMENT 'Labels exactly as AI_CLASSIFY returned them, before the rules in file 014';

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types_ai = complaint_types
WHERE complaint_types_ai IS NULL AND complaint_types IS NOT NULL;

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = ARRAY_REMOVE(complaint_types, 'late_delivery'::VARIANT)
WHERE ARRAY_CONTAINS('not_delivered'::VARIANT, complaint_types)
  AND ARRAY_CONTAINS('late_delivery'::VARIANT, complaint_types);

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = ARRAY_REMOVE(complaint_types, 'wrong_item'::VARIANT)
WHERE ARRAY_CONTAINS('missing_items'::VARIANT, complaint_types)
  AND ARRAY_CONTAINS('wrong_item'::VARIANT, complaint_types);

UPDATE KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED
SET complaint_types = ARRAY_REMOVE(complaint_types, 'other'::VARIANT)
WHERE ARRAY_CONTAINS('other'::VARIANT, complaint_types) AND ARRAY_SIZE(complaint_types) > 1;

-- Checks: how many rows each rule changed, and the label spread after the rules.
SELECT COUNT_IF(ARRAY_CONTAINS('late_delivery'::VARIANT, complaint_types_ai)
                AND NOT ARRAY_CONTAINS('late_delivery'::VARIANT, complaint_types)) AS rule1_late_removed,
       COUNT_IF(ARRAY_CONTAINS('wrong_item'::VARIANT, complaint_types_ai)
                AND NOT ARRAY_CONTAINS('wrong_item'::VARIANT, complaint_types)) AS rule2_wrong_item_removed,
       COUNT_IF(ARRAY_CONTAINS('other'::VARIANT, complaint_types_ai)
                AND NOT ARRAY_CONTAINS('other'::VARIANT, complaint_types)) AS rule3_other_removed,
       COUNT(*) AS enriched_rows
FROM KOMPASS_DB.REVIEWS.REVIEWS_ENRICHED WHERE complaint_types IS NOT NULL;
