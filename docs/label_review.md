# Label review: AI_CLASSIFY complaint types and AI_SENTIMENT (60 rows)

Method: I labelled each row from the text alone first, then compared my set with the AI's set. "Agree" means the sets are identical. An empty AI set counts as no overlap with "other".

## 1. Summary

| Metric | Value |
|---|---|
| Rows reviewed | 60 |
| Agree (exact set) | 45 |
| Partial | 10 |
| Disagree | 5 |
| Exact-set agreement | **75.0%** |
| Rows where the AI returned an empty set `[]` | 4 (19, 29, 39, 49) |

Label-level results (AI = AI-assigned, Me = reviewer-assigned, Both = assigned by both):

| Label | AI | Me | Both | Precision | Recall |
|---|---|---|---|---|---|
| late_delivery | 6 | 5 | 5 | 83% | 100% |
| not_delivered | 6 | 7 | 6 | 100% | 86% |
| wrong_item | 6 | 2 | 2 | **33%** | 100% |
| missing_items | 3 | 4 | 3 | 100% | 75% |
| damaged_or_defective | 1 | 1 | 1 | 100% | 100% |
| poor_quality | 3 | 3 | 3 | 100% | 100% |
| seller_communication | 0 | 0 | 0 | n/a | n/a |
| refund_or_return | 1 | 1 | 1 | 100% | 100% |
| price_or_value | 2 | 4 | 2 | 100% | **50%** |
| praise | 40 | 41 | 39 | 97.5% | 95% |
| other | 3 | 4 | 1 | **33%** | **25%** |

Caveat: the sample has 40 praise-only reviews, so the 75% figure is mostly driven by easy positive rows. On the 25 rows where I assigned anything other than praise alone, exact agreement is only 13 of 25 (52%).

## 2. Partial and disagree rows

| Row | ID | Text (truncated) | AI | Me | Verdict | Reason |
|---|---|---|---|---|---|---|
| 4 | 0adda883 | I had major problems with redelivery of my product and it never arrived, I have cancelled my order... | not_delivered, late_delivery, refund_or_return | not_delivered, refund_or_return | partial | The order never arrived, so late_delivery should not also be set. |
| 5 | b04d47ed | Good. Good delivery...though tracking is spotty | praise | praise, other | partial | The tracking complaint does not fit any label, so it needs other. |
| 9 | a73dee9a | it is missing the other xbox one peice that goes over the dvd drive. it only gave me the rubberized case... | missing_items, wrong_item | missing_items | partial | Part of the order is missing. Nothing wrong was sent. |
| 11 | e4d76f28 | Wrong item. Good evening. I ordered a black pillowcase and got a brown one... | wrong_item, praise | wrong_item | partial | Praise is a false positive, probably triggered by "Good evening". |
| 13 | ff731909 | Excellent product and price | praise | praise, price_or_value | partial | Price is mentioned. Rows 12 and 41 got price_or_value for the same kind of remark, so this is inconsistent. |
| 23 | ad68e071 | The clippers are very good... for the price it is perfect, I liked it very much .. | praise | praise, price_or_value | partial | Same inconsistency as row 13: the value comment was missed. |
| 24 | 889a749f | how can i review the product? the only thing i can review is the delivery which is late. | late_delivery | late_delivery, not_delivered | partial | The customer has not received the product yet. |
| 28 | 3b3d8111 | Terrible quality product, not as per image, flimsy and fragile | poor_quality, other | poor_quality | partial | "Not as per image" already fits poor_quality ("lower than described"), so other is extra. |
| 42 | 202beb11 | Wrong quantity. On 06/06/2018 I purchased 2 cases and 1 external hard drive... I only received 1 case... | wrong_item, missing_items | missing_items | partial | A short shipment is missing_items. The "quantity" wording in the wrong_item description caused the overlap. |
| 48 | f215425a | great shop, bought brown wallet, but shop contacted me, told me brown oos and would give black, accepted black... | praise, wrong_item | praise | partial | The customer agreed to the substitute in advance, so this is not a complaint. |
| 19 | 27419c5a | t | [] | other | disagree | The AI returned no label. The taxonomy says "other" when nothing else fits. |
| 25 | b22882aa | ...it says Kit with anti-residue shampoo and volume reducer, but only step 1 came PROCON FOR SURE | wrong_item, other | missing_items | disagree | Only part of the kit arrived, which is missing_items. Both AI labels are wrong. |
| 29 | 80d12211 | ten | [] | praise | disagree | "Ten" is the Brazilian top grade ("nota 10"), so this is praise. The sentiment model got it right; the classifier did not. |
| 39 | 271df646 | ok | [] | other | disagree | The AI returned an empty set instead of other. |
| 49 | d70db5d9 | You are [AGE]. <BR>Thanks. | [] | praise | disagree | This is almost certainly "Vocês são 10" ("you're a 10"). The redactor mistook the 10 for an age, and that destroyed the meaning. |

## 3. Systematic patterns and suggestions

1. **wrong_item is overused (precision 33%).** It fires on missing parts (rows 9, 25, 42) and on agreed substitutions (row 48). The cause is the word "quantity" in its description, which overlaps with missing_items.
   *Suggestion:* reword it as "wrong_item: a different product, colour or size was sent instead of what was ordered. NOT for missing or short-shipped items (use missing_items). NOT for substitutes the customer agreed to." Reword missing_items as "only part of the order arrived, including fewer units than ordered or a missing kit component."
2. **other is misused, and empty sets appear (other precision 33%, recall 25%, plus 4 rows with `[]`).** The AI puts other next to a label that already fits (rows 25, 28). It also returns `[]` where other or praise is needed (rows 19, 29, 39, 49), and it misses minor complaints that no label covers (row 5, tracking).
   *Suggestion:* describe other as "use ONLY when no other label applies, including very short or unclear texts." In SQL, replace an empty array with `['other']` after the call.
3. **price_or_value is applied inconsistently (recall 50%).** Positive value remarks are tagged in rows 12 and 41 but missed in rows 13 and 23. The description does not say whether positive mentions count.
   *Suggestion:* decide on a rule. Either "any mention of price or value, positive or negative", or rename the label to `price_complaint` and leave positive value remarks to praise.
4. **Smaller issues:**
   - late_delivery is added to orders that never arrived (row 4). Add "the item eventually arrived" to the late_delivery description.
   - not_delivered is missed when non-receipt is only implied (row 24).
   - Praise fires on greetings (row 11). Describe praise as "positive feedback about the product, delivery or seller; ignore greetings and politeness."
   - Brazilian rating slang ("10", "ten", "nota 10") should be described as praise.
5. **Data or pipeline issues:**
   - Row 42's SENTIMENT value is truncated in the file.
   - The file ends with `== ai_cost` and `== projection` sections that contain only `ERROR 001003 (42000): SQL compilation error`, so the cost and projection queries failed.

## 4. PII and sentiment findings

**PII leaks: none found.** No person names, emails, phone numbers or street addresses remain.
- Row 49: over-redaction. "10" (a grade) was replaced with `[AGE]`, which destroyed the meaning. The redaction rule for numbers should be tightened.
- Row 25: "lannister" is most likely a mistranslation of "lojista" (shopkeeper), not a name. It is not PII.
- Order dates (rows 21, 42, 51) are not personal data.

**Wrong sentiment:**
- Row 15 ("Still waiting for the product to arrive.", score 1) is labelled `neutral`. It should be negative.
- Row 42: the sentiment value is missing or truncated.
- No other clear errors. Row 6 is labelled negative despite a score of 5, which is correct: the text describes a fault.
