# Evals

`golden.yaml` holds every case. Truth is SQL computed at run time, so cases stay right as data changes.

| Run | Command | Cases | AI credits |
| --- | --- | --- | --- |
| Pull request gate (automatic, `.github/workflows/evals-pr.yml`) | `python -m kompass.evals --gate pr` | cases tagged `gate: pr`: retrieval, cross-market refusals, the Olist sales tie-out, prompt injection, currency | about 0.4 |
| Full set (on demand: Actions → Snowflake → `evals`) | `python -m kompass.evals` | all 23 | about 2 |
| Selected cases | `python -m kompass.evals --only <id>,<id>` | the named cases | per agent call about 0.15 |

Add a case for every problem seen in a demo, so it stays fixed (examples: `s_currency`, `s_no_false_offers`).
