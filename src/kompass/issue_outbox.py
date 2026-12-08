"""Open the GitHub issues queued in KOMPASS_DB.OPS.ISSUE_OUTBOX (K1.19).

Runs in GitHub Actions with the workflow's own GITHUB_TOKEN (issues: write on this repo only).
Usage: python -m kompass.issue_outbox
"""
import os
import sys

import requests

from kompass.snow import connect, query

REPO = os.environ.get("GITHUB_REPOSITORY", "Kronus4k/kompass")
FOOTER = "\n\n_Requested by a Kompass agent in Snowflake ({who}); opened by the issue-outbox workflow._"


def open_issue(token: str, title: str, body: str, who: str) -> tuple[bool, str]:
    r = requests.post(
        f"https://api.github.com/repos/{REPO}/issues",
        headers={"Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json",
                 "X-GitHub-Api-Version": "2022-11-28"},
        json={"title": title, "body": (body or "") + FOOTER.format(who=who), "labels": ["kompass-agent"]},
        timeout=20)
    data = r.json() if r.content else {}
    if r.status_code == 201:
        return True, data["html_url"]
    return False, f"{r.status_code}: {data.get('message')}"


def main() -> int:
    token = os.environ["GITHUB_TOKEN"]
    with connect() as conn:
        rows = query(conn, "SELECT request_id, requested_by, title, body FROM KOMPASS_DB.OPS.ISSUE_OUTBOX "
                           "WHERE status = 'pending' ORDER BY request_id LIMIT 5")
        print(f"{len(rows)} pending")
        for row in rows:
            ok, result = open_issue(token, row["TITLE"], row["BODY"], row["REQUESTED_BY"])
            query(conn, "UPDATE KOMPASS_DB.OPS.ISSUE_OUTBOX SET status = %s, issue_url = %s, error = %s, "
                        "processed_at = CURRENT_TIMESTAMP() WHERE request_id = %s",
                  ("opened" if ok else "failed", result if ok else None, None if ok else result, row["REQUEST_ID"]))
            print(("OPENED " if ok else "FAILED ") + str(row["REQUEST_ID"]) + " " + result)
    return 0


if __name__ == "__main__":
    sys.exit(main())
