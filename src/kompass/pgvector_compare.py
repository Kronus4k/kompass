"""pgvector vs Cortex Search on the same reviews, same embedding model, same retrieval cases.

1. Reads KOMPASS_DB.SERVE.REVIEW_EMBEDDINGS (arctic-embed-m-v1.5, built once in Snowflake) and
   loads it into Postgres with pgvector, one HNSW index (cosine).
2. For each retrieval case in evals/golden.yaml (kind retrieval, a review search service), embeds
   the query once in Snowflake with the same model, then:
     - pgvector: top 5 by cosine distance within the case's market (pure vector search);
     - Cortex Search: top 5 from the market's service (hybrid: vector + keyword + reranking).
3. Scores both with the same rule as the evals (precision@5 on the expected complaint label) and
   times each query 5 times (median, query only: the query embedding is excluded on both sides
   for pgvector, and Cortex Search embeds inside its own call, so its latency includes that).

Usage: python -m kompass.pgvector_compare   (env PG_DSN, plus the Snowflake env of kompass.snow)
"""

from __future__ import annotations

import json
import os
import statistics
import sys
import time
from pathlib import Path

import yaml

GOLDEN = Path(__file__).resolve().parents[2] / "evals" / "golden.yaml"
MODEL = "snowflake-arctic-embed-m-v1.5"
DIMS = 768
K = 5
REPEATS = 5


def labels(value) -> list:
    if value is None:
        return []
    return json.loads(value) if isinstance(value, str) else list(value)


def main() -> int:
    import psycopg
    from kompass.evals import search
    from kompass.snow import connect, query

    cases = [c for c in yaml.safe_load(GOLDEN.read_text(encoding="utf-8"))["cases"]
             if c["kind"] == "retrieval" and "expected_label" in c]
    with connect() as sf, psycopg.connect(os.environ["PG_DSN"], autocommit=True) as pg:
        rows = query(sf, "SELECT review_key, market_code, complaint_types, embedding::ARRAY AS emb "
                         "FROM KOMPASS_DB.SERVE.REVIEW_EMBEDDINGS WHERE embedding IS NOT NULL")
        print(f"Loaded {len(rows)} embeddings from Snowflake")
        pg.execute("CREATE EXTENSION IF NOT EXISTS vector")
        pg.execute("DROP TABLE IF EXISTS reviews")
        pg.execute(f"CREATE TABLE reviews (review_key text PRIMARY KEY, market_code text, "
                   f"complaint_types jsonb, embedding vector({DIMS}))")
        start = time.perf_counter()
        with pg.cursor() as cur:
            with cur.copy("COPY reviews (review_key, market_code, complaint_types, embedding) FROM STDIN") as copy:
                for r in rows:
                    emb = labels(r["EMB"])
                    copy.write_row((r["REVIEW_KEY"], r["MARKET_CODE"], json.dumps(labels(r["COMPLAINT_TYPES"])),
                                    "[" + ",".join(f"{x:.7f}" for x in emb) + "]"))
        load_s = time.perf_counter() - start
        start = time.perf_counter()
        pg.execute("CREATE INDEX ON reviews USING hnsw (embedding vector_cosine_ops)")
        index_s = time.perf_counter() - start
        pg.execute("ANALYZE reviews")
        print(f"Postgres load {load_s:.1f}s, HNSW index {index_s:.1f}s")

        results = []
        for c in cases:
            market = c["service"].rsplit("REVIEW_SEARCH_", 1)[1]
            qvec = labels(query(sf, "SELECT AI_EMBED(%s, %s)::ARRAY AS v", (MODEL, c["query"]))[0]["V"])
            qtxt = "[" + ",".join(f"{x:.7f}" for x in qvec) + "]"

            pg_times, pg_hits = [], []
            for _ in range(REPEATS):
                t = time.perf_counter()
                pg_hits = pg.execute(
                    "SELECT review_key, complaint_types FROM reviews WHERE market_code = %s "
                    "ORDER BY embedding <=> %s::vector LIMIT %s", (market, qtxt, K)).fetchall()
                pg_times.append((time.perf_counter() - t) * 1000)
            pg_prec = sum(c["expected_label"] in labels(h[1]) for h in pg_hits) / K

            cs_times, cs_hits = [], []
            for _ in range(REPEATS):
                t = time.perf_counter()
                cs_hits = search(sf, c["service"], c["query"], K)
                cs_times.append((time.perf_counter() - t) * 1000)
            cs_prec = sum(c["expected_label"] in labels(h.get("complaint_types")) for h in cs_hits) / K

            overlap = len({h[0] for h in pg_hits} & {h.get("review_key") for h in cs_hits})
            results.append((c["id"], market, c["expected_label"], pg_prec, cs_prec,
                            statistics.median(pg_times), statistics.median(cs_times), overlap))

    print("\n| Case | Market | Expected label | pgvector precision@5 | Cortex Search precision@5 "
          "| pgvector ms (median) | Cortex Search ms (median) | Same results in top 5 |")
    print("| --- | --- | --- | --- | --- | --- | --- | --- |")
    for cid, m, lab, pp, cp, pt, ct, ov in results:
        print(f"| {cid} | {m} | {lab} | {pp:.1f} | {cp:.1f} | {pt:.1f} | {ct:.0f} | {ov} of 5 |")
    n = len(results)
    print(f"| **mean** | | | **{sum(r[3] for r in results) / n:.2f}** | **{sum(r[4] for r in results) / n:.2f}** "
          f"| **{statistics.median(r[5] for r in results):.1f}** | **{statistics.median(r[6] for r in results):.0f}** | |")
    return 0


if __name__ == "__main__":
    sys.exit(main())
