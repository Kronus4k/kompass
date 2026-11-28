# Decisions

| ID | Decision | Why | Alternative rejected |
| --- | --- | --- | --- |
| K1.1 | Kompass is its own repo and database (`KOMPASS_DB`), reading Slussen's Bronze and Gold | Slussen's results stay separate and proven; rollback is one `DROP DATABASE` | AI objects inside `ECOM_DB` |
| K1.2 | One owner role, `KOMPASS_DEPLOYER`, mapped to `ALL` in Slussen's `MARKET_ACCESS` | Builds marts across markets; RAP_MARKET hides Gold from unmapped roles | Granting analysts' roles to the deployer |
| K1.3 | CI connects with a key-pair service user; the key lives only in GitHub secrets | No passwords, nothing in the repo, nothing in the agent's hands | Personal credentials in CI |
| K1.4 | Deploy files are applied once each and tracked by checksum; edits to an applied file fail | Reruns never repeat paid AI work by accident | Rerunning every file on every deploy |
| K1.5 | Analysts get no access to `KOMPASS_DB` until RAP_MARKET is attached to its tables | Fail closed while the layer is built | Granting reads first, policy later |
| K1.6 | Every commit is authored by the owner; CI fails on Claude attribution | Contributors stay the owner's alone | — |
| K1.7 | One Cortex Search service and one agent per market, granted per market; plus KOMPASS_ALL for roles with all markets | A search service answers as its owner, so a row access policy does not filter its results, and a filter passed by a caller or an agent is a request, not a control; a grant is | One search service with a market filter |
| K1.8 | Reviews are translated to English before redaction and classification; only the redacted English text leaves `KOMPASS_DB.REVIEWS` | AI_REDACT and AI_CLASSIFY work best on English, and the redacted text is what search, the agent and evals see | Classifying and indexing the Portuguese original |
| K1.9 | Paid AI steps run once: sample of 500 first, then the full run behind a cost gate on measured sample credits (ceiling 5 credits) | Cost known before it is spent; a rerun never repeats paid work | One full run, cost seen afterwards |
| K1.10 | The MCP server exposes the agents only, no SQL execution tool | The agent's instructions and the caller's grants decide what runs | Exposing SYSTEM_EXECUTE_SQL to MCP clients |
| K1.11 | Enrich a stratified sample (up to 1,200 reviews with text per market, all of Norte) with sample weights, not all 42,182 reviews; sentiment from the review score instead of AI_SENTIMENT | The cost gate measured 0.79 credits for 500 reviews, projecting about 67 credits for all of them against a 10-credit ceiling; 1,200 per market gives about +/- 2.3 points on a 20% rate | Full enrichment; raising the ceiling overnight without the owner |
| K1.12 | Label descriptions v2 after an independent review of 60 labels (75% exact agreement, 52% on complaint rows) | wrong_item and other were overused; short shipments belong to missing_items; empty label sets become other | Keeping v1 |
