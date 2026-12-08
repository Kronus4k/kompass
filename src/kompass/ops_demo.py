"""Ask KOMPASS_OPS one docs question and one issue request, without opening a public issue:
the queued request is marked 'test' so the issue-outbox workflow skips it.
Usage: python -m kompass.ops_demo
"""
import sys

from kompass.evals import agent_run
from kompass.snow import connect, query

QUESTIONS = [
    "How do I restart the Slussen pipeline after a failed load?",
    "Open an issue to add a short restart checklist to the Slussen runbook, based on what the docs say.",
]


def main() -> int:
    with connect() as conn:
        before = query(conn, "SELECT COALESCE(MAX(request_id), 0) AS n FROM KOMPASS_DB.OPS.ISSUE_OUTBOX")[0]["N"]
        for q in QUESTIONS:
            out = agent_run(conn, "KOMPASS_OPS", q)
            print(f"\nQ: {q}\nstatus {out['status']}, {out['latency_s']} s, error: {out.get('error')}\nA: {out['text']}")
        rows = query(conn, "SELECT request_id, title, body FROM KOMPASS_DB.OPS.ISSUE_OUTBOX WHERE request_id > %s", (before,))
        for r in rows:
            print(f"\nQUEUED {r['REQUEST_ID']}: {r['TITLE']}\n{r['BODY']}")
        query(conn, "UPDATE KOMPASS_DB.OPS.ISSUE_OUTBOX SET status = 'test', processed_at = CURRENT_TIMESTAMP() "
                    "WHERE request_id > %s AND status = 'pending'", (before,))
        print(f"\n{len(rows)} request(s) queued by the agent, marked test (not opened)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
