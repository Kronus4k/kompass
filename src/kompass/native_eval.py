"""Run Snowflake's native agent evaluation (EXECUTE_AI_EVALUATION) and print the scores.

Uploads evals/native/kompass_all.yaml to @KOMPASS_DB.OPS.EVAL_CONFIG, starts a run, polls its
status, then reads the per-question metrics with SNOWFLAKE.LOCAL.GET_AI_EVALUATION_DATA.
Needs EXECUTE TASK ON ACCOUNT for KOMPASS_DEPLOYER. Usage: python -m kompass.native_eval
"""

from __future__ import annotations

import datetime as dt
import sys
import time
from pathlib import Path

CONFIG = Path(__file__).resolve().parents[2] / "evals" / "native" / "kompass_all.yaml"
STAGE_PATH = "@KOMPASS_DB.OPS.EVAL_CONFIG/kompass_all.yaml"


def main() -> int:
    from kompass.snow import connect, query

    run = "kompass-all-" + dt.datetime.utcnow().strftime("%Y%m%d-%H%M")
    with connect() as conn:
        query(conn, "USE SCHEMA KOMPASS_DB.OPS")
        query(conn, f"PUT file://{CONFIG} @KOMPASS_DB.OPS.EVAL_CONFIG AUTO_COMPRESS = FALSE OVERWRITE = TRUE")
        print("START", query(conn, "CALL EXECUTE_AI_EVALUATION('START', OBJECT_CONSTRUCT('run_name', %s), %s)",
                             (run, STAGE_PATH)))
        status = []
        for _ in range(60):  # up to 30 minutes
            time.sleep(30)
            status = query(conn, "CALL EXECUTE_AI_EVALUATION('STATUS', OBJECT_CONSTRUCT('run_name', %s), %s)",
                           (run, STAGE_PATH))
            text = str(status).upper()
            print("STATUS", status)
            if any(s in text for s in ("COMPLETED", "FAILED", "CANCELLED", "PARTIALLY")):
                break
        rows = query(conn, "SELECT * FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_EVALUATION_DATA("
                           "'KOMPASS_DB', 'SERVE', 'KOMPASS_ALL', 'CORTEX AGENT', %s))", (run,))
        print(f"{len(rows)} result rows for run {run}")
        for r in rows[:40]:
            print("  ", {k: v for k, v in r.items() if k in (
                "INPUT", "METRIC_NAME", "EVAL_AGG_SCORE", "SCORE", "EXPLANATION")} or r)
    return 0


if __name__ == "__main__":
    sys.exit(main())
