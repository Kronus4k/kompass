# pgvector vs Cortex Search

**Cortex Search found the right reviews more often (mean precision@5 0.97 against 0.73); pgvector answered far faster (0.7 ms against 359 ms) but only measures the index lookup.** For Kompass, Cortex Search stays: answer quality matters more than milliseconds here, and it keeps the data and access control in Snowflake.

Same reviews (5,683: the analysed sample plus the planted test review), same embedding model (`snowflake-arctic-embed-m-v1.5`, 768 dimensions), same 6 retrieval cases and the same scoring rule as [evals/golden.yaml](../evals/golden.yaml). Run in GitHub Actions on 2026-12-05 (workflow run 47458663729), [src/kompass/pgvector_compare.py](../src/kompass/pgvector_compare.py).

| Case | Market | Expected label | pgvector precision@5 | Cortex Search precision@5 | pgvector ms (median) | Cortex Search ms (median) | Same results in top 5 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| r_late_norte | NORTE | late_delivery | 1.0 | 1.0 | 0.7 | 390 | 1 of 5 |
| r_damaged_sudeste | SUDESTE | damaged_or_defective | 0.2 | 1.0 | 0.7 | 426 | 0 of 5 |
| r_wrong_item_sudeste | SUDESTE | wrong_item | 0.2 | 1.0 | 0.7 | 377 | 0 of 5 |
| r_not_delivered_sul | SUL | not_delivered | 1.0 | 0.8 | 0.7 | 313 | 0 of 5 |
| r_missing_nordeste | NORDESTE | missing_items | 1.0 | 1.0 | 0.7 | 341 | 0 of 5 |
| r_praise_centro_oeste | CENTRO_OESTE | praise | 1.0 | 1.0 | 0.7 | 332 | 1 of 5 |
| **mean** | | | **0.73** | **0.97** | **0.7** | **359** | |

## How each side was run

| | pgvector | Cortex Search |
| --- | --- | --- |
| Where | Postgres 17 with pgvector, service container in the CI job | Snowflake, one service per market |
| Index | HNSW, cosine distance, default parameters | managed by Snowflake |
| Ranking | pure vector similarity | hybrid: vector and keyword, then reranking |
| Market isolation | `WHERE market_code = ...` in the query | a separate service per market, granted per role (K1.7) |
| Query embedding | `AI_EMBED` in Snowflake, made once per case, **not** in the timing | inside the service call, so **in** the timing |
| Latency measured | the SQL query alone, on the same machine as the database | the full round trip from CI to Snowflake |
| Load | 5,683 vectors in 2.2 s, HNSW index in 1.3 s | built by the service from `REVIEW_FACTS` |

## What it shows

- **Quality.** Cortex Search scored 0.97, pgvector 0.73. The two gaps are both in Sudeste, the largest market: for "product arrived broken" and "I received a different product", pure vector search returned reviews that are about the same topic in general (delivery, the product) but not the specific problem. Keyword matching and reranking pick the specific words.
- **Different results.** Even where both scored 1.0, they shared at most 1 of the top 5 reviews: many reviews fit each query, and the two rankings pick different ones.
- **Speed.** pgvector's 0.7 ms is the index lookup on a local database; a real application would add the query embedding call (a Snowflake or model round trip) and its own network hops. Cortex Search's 359 ms includes all of that. The numbers are not like for like, and the table says so.
- **Operations.** pgvector needs a database to run, an export of the vectors, a refresh when reviews change, and its own access control: a `WHERE` clause is a filter, not a grant. Cortex Search refreshes from the source table and isolates markets by grant.

## When pgvector is the better choice

When the application already lives in Postgres, needs single-digit-millisecond lookups, and the team owns embedding refresh and access control. When the data and its governance live in Snowflake, as here, Cortex Search is the simpler and, on this test, more accurate choice.

## Limits of this test

6 queries, 5 results each, relevance judged by the AI complaint labels (checked by two independent reviews, not by people). Default HNSW settings; no tuning on either side. Enough to show the direction, not to rank the engines in general.
