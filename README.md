# Kompass

Agentic AI on Snowflake: RAG and vector search over customer reviews (Cortex Search), a Cortex Agent served over MCP, and evals that prove every answer: numbers tie out, retrieval is measured, markets stay isolated.

Kompass reads from [Slussen](https://github.com/Kronus4k/slussen), my governed Snowflake commerce platform, and builds everything in its own database, `KOMPASS_DB`. Slussen's objects and results stay untouched.

> **Status:** under construction (sprint started 2026-11-28). Sections below fill in as each piece lands.

## The business question

Why do customers stop buying, and what are they telling us? Slussen measures retention; customer reviews explain it. Kompass answers questions like *"Why did Norte's month-1 retention drop, and show me what customers said"* with numbers from the semantic layer and evidence from the reviews, under the same market rules as the dashboard.

## How it works

| Step | What | Snowflake feature |
| --- | --- | --- |
| 1 | Reviews from Slussen Bronze, translated, scored and classified into complaint types | `AI_TRANSLATE`, `AI_SENTIMENT`, `AI_CLASSIFY` |
| 2 | Redacted review text indexed for hybrid (vector + keyword) search | Cortex Search |
| 3 | Complaint metrics next to Slussen's retention, in a semantic view | Semantic view, Cortex Analyst |
| 4 | An agent that picks numbers or evidence for each question | Cortex Agent |
| 5 | The agent served to any MCP client (Claude Desktop, VS Code) | Snowflake-managed MCP server |
| 6 | Evals: numeric tie-outs, retrieval recall, groundedness, security | Python, results in `KOMPASS_DB.OPS` |

## Access and safety

- One owner role, `KOMPASS_DEPLOYER`, and one key-pair service user for CI. No passwords, no keys in the repo.
- Analysts see nothing in `KOMPASS_DB` until Slussen's market row access policy is attached to its tables.
- CI checks every commit for account identifiers and key material.

## Repository layout

```
snowflake/setup/    run once by a human admin (roles, users, grants)
snowflake/deploy/   applied in order by CI, each file once (tracked in KOMPASS_DB.OPS.MIGRATIONS)
src/kompass/        connection, deploy runner, smoke test
scripts/            key-pair bootstrap, repo checks
docs/decisions.md   decision log
```

## Running it

1. Admin, once: `scripts\bootstrap\01_keypair.cmd`, then `snowflake/setup/00_kompass_setup.sql` in Snowsight (Run All), then set the user's public key.
2. GitHub secrets: `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER`, `SNOWFLAKE_PRIVATE_KEY`, `SNOWFLAKE_PRIVATE_KEY_PASSPHRASE`.
3. Actions → Snowflake → Run workflow: `smoke`, then `deploy`.
