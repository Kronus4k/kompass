# Independent Label Review v2 (AI_CLASSIFY complaint types)

Method: I labelled every row from TEXT_EN_REDACTED alone, using the v2 taxonomy, before comparing with COMPLAINT_TYPES. SENTIMENT ignored.

## 1. Summary

| Metric | Value |
|---|---|
| Rows reviewed | 60 |
| Agree (same set) | 45 |
| Partial (overlap) | 11 |
| Disagree (no overlap) | 4 |
| Exact-set agreement | **75.0%** (45/60) |
| Rows where I assigned anything other than praise alone | 22 |
| Exact agreement on those 22 rows | **45.5%** (10/22) |
| Exact agreement on my praise-only rows | 92.1% (35/38) |
| Micro precision / recall (all labels) | 78.7% (59/75) / 93.7% (59/63) |

Most of the 75% comes from easy praise rows. On rows with real complaints, AI and I match fewer than half the time.

## 2. Label-level

| Label | AI count | My count | Both | Precision | Recall |
|---|---|---|---|---|---|
| late_delivery | 6 | 0 | 0 | 0.0% | n/a |
| not_delivered | 6 | 7 | 6 | 100% | 85.7% |
| wrong_item | 6 | 2 | 2 | 33.3% | 100% |
| missing_items | 3 | 4 | 3 | 100% | 75.0% |
| damaged_or_defective | 1 | 1 | 1 | 100% | 100% |
| poor_quality | 3 | 3 | 3 | 100% | 100% |
| seller_communication | 0 | 0 | 0 | n/a | n/a |
| refund_or_return | 1 | 1 | 1 | 100% | 100% |
| price_or_value | 2 | 1 | 1 | 50.0% | 100% |
| praise | 42 | 40 | 39 | 92.9% | 97.5% |
| other | 5 | 4 | 3 | 60.0% | 75.0% |

(Precision = both / AI count, recall = both / my count, with my labels as reference.)

## 3. Partial and disagree rows

| # | ID | Text (max 150) | AI | Mine | Verdict | Reason |
|---|---|---|---|---|---|---|
| 1 | 97ee44fc | Didn't arrive on time. I didn't receive it. It's past the date of delivery. | late_delivery, not_delivered | not_delivered | partial | Not received, so late_delivery ("arrived, but late") does not apply |
| 4 | 0adda883 | I had major problems with redelivery of my product and it never arrived, I have cancelled my order and will hardly buy again | not_delivered, late_delivery, refund_or_return | not_delivered, refund_or_return | partial | "Never arrived" rules out late_delivery |
| 9 | a73dee9a | it is missing the other xbox one peice that goes over the dvd drive. it only gave me the rubberized case for the controller. | missing_items, wrong_item | missing_items | partial | Missing part of the product, not a different product |
| 11 | e4d76f28 | Wrong item. Good evening. I ordered a black pillowcase and got a brown one... | wrong_item, praise | wrong_item | partial | "Good evening" is a greeting, not praise |
| 12 | 071a678b | Good. Delivery was fast and the perfume is good but I have smelt better ones but for the price its worth it | praise, price_or_value | praise | partial | "Worth it for the price" is a positive price remark, so praise only |
| 21 | 980f947b | Product not received. Hi! I haven't received the product yet and the deadline informs to delivery would be for 04/06/2018, but so far nothing...... | not_delivered, late_delivery | not_delivered | partial | Still waiting, so late_delivery does not apply |
| 24 | 889a749f | how can i review the product? the only thing i can review is the delivery which is late. | late_delivery | not_delivered | disagree | Customer cannot review the product because it has not arrived |
| 25 | b22882aa | I am simply outraged with the lannister I bought this product and in the product information it says Kit with anti-residue shampoo and volume reducer, | wrong_item, other | missing_items | disagree | Only step 1 of the kit came: parts missing. "other" should never sit beside a real label |
| 35 | 89c0a03e | My delivery was not made. I thought it would not go past the time that was given. They said they came but no one heard the bell. That's what happens | not_delivered, late_delivery | not_delivered | partial | Delivery failed, nothing arrived |
| 42 | 202beb11 | Wrong quantity. On 06/06/2018 I purchased 2 cases and 1 external hard drive. On 12/06/2018 I only received 1 case and the invoice that came with the | missing_items, wrong_item | missing_items | partial | Short shipment is explicitly excluded from wrong_item. The phrase "Wrong quantity" misled the model |
| 48 | f215425a | great shop, bought brown wallet, but shop contacted me, told me brown oos and would give black, accepted black. more shops like this that have respons | praise, wrong_item | praise | partial | Substitution was agreed in advance, so the customer is not complaining |
| 49 | d70db5d9 | You are [AGE].  <BR>Thanks. | other | praise | disagree | Probably "Vocês são 10" (a grade of 10) with the 10 wrongly redacted as [AGE]; "Thanks" is positive anyway |
| 50 | 25a3b564 | Reasonable. Just the image from photos is very poor. Rest is fine. | poor_quality, praise | poor_quality | partial | "Reasonable / rest is fine" (score 2) is lukewarm, not praise |
| 51 | e3c160b9 | The store's delivery deadline was 03/05/2018. I still have not received the product. I have read several complaints about delays from this store....w | late_delivery, not_delivered | not_delivered | partial | Not received, so late_delivery does not apply |
| 58 | edf10ccc | Product delivered as expected. | praise | other | disagree | Neutral statement with no positive feedback |

Borderline rows I accepted as agree: row 5 ("tracking is spotty", no label fits, so praise only) and row 31 ("Thanks I just received my product!!", praise).

## 4. Remaining systematic patterns and suggestions

1. **late_delivery fires alongside not_delivered every time (6 of 6 false positives).** The v2 wording "the order arrived" is not enough, because the model reads "past the deadline" as late. Fix with a deterministic post-processing rule in SQL: if `not_delivered` is present, remove `late_delivery`. Also add "Do NOT use if the item has not arrived yet" to the description.
2. **wrong_item is over-applied (precision 33%).** It fires on short shipments (rows 9 and 42, triggered by the word "wrong quantity"), on partial kits (row 25), and on agreed substitutions (row 48). Fix: add a post-rule that drops `wrong_item` when `missing_items` is present unless the text names a different model, colour or size. Add to the description: "not missing parts or kit components; not a substitution the customer agreed to".
3. **praise and other leak in as filler.** Greetings ("Good evening"), lukewarm comments ("rest is fine") and neutral statements ("delivered as expected") get praise. "other" sits beside real labels (row 25), even though the taxonomy says it is exclusive. Fix: a post-rule that drops `other` whenever another label is present, and a praise description that says greetings, "ok" and "as expected" are not praise.
4. **price_or_value still triggers on positive price remarks (row 12)**, even though v2 says not to. Fix: add an example such as "worth it for the price = praise, not price_or_value", or require a negative price word.
5. **Redaction artifact (row 49):** the PII step replaced a grade ("10") with [AGE], so the classifier lost the signal. Exclude standalone numbers 0-10 next to "you are" or "nota" from age redaction.
6. **Coverage gap:** seller_communication was never assigned by either of us, and late_delivery had no true case in this sample. A stratified sample of low-score reviews is needed to test those labels.

Expected impact: post-rules 1-3 alone would turn rows 1, 4, 9, 21, 35, 42 and 51 into agreements (row 25 would improve but still be wrong). That takes exact agreement from 75% to about 87% (52/60) with no change to the model.
