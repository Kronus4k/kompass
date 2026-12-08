-- REST tool: stored procedures that call the GitHub REST API through the external access
-- integration KOMPASS_GITHUB_EAI (setup/03_github_rest.sql). The token is a Snowflake secret;
-- the procedures run as owner, so callers use the token without being able to read it.
-- Guardrails in code, not in the prompt: one fixed repository, a label on every issue, length
-- limits, at most 5 issues a day, and every call logged in OPS.AGENT_ACTIONS.

CREATE TABLE IF NOT EXISTS KOMPASS_DB.OPS.AGENT_ACTIONS (
  action_at    TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP(),
  action       VARCHAR,
  caller_role  VARCHAR,
  title        VARCHAR,
  status_code  NUMBER,
  result_url   VARCHAR,
  error        VARCHAR
) COMMENT = 'Every action a Kompass agent tool takes outside Snowflake';

CREATE OR REPLACE PROCEDURE KOMPASS_DB.OPS.CHECK_GITHUB_ACCESS()
  RETURNS VARIANT
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.11'
  PACKAGES = ('snowflake-snowpark-python', 'requests')
  HANDLER = 'run'
  EXTERNAL_ACCESS_INTEGRATIONS = (KOMPASS_GITHUB_EAI)
  SECRETS = ('token' = KOMPASS_DB.OPS.GITHUB_TOKEN)
  COMMENT = 'Read-only check that the GitHub token works for Kronus4k/kompass'
  EXECUTE AS OWNER
AS
$$
import _snowflake, requests

def run(session):
    r = requests.get(
        "https://api.github.com/repos/Kronus4k/kompass",
        headers={"Authorization": "Bearer " + _snowflake.get_generic_secret_string("token"),
                 "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"},
        timeout=15)
    body = r.json() if r.headers.get("content-type", "").startswith("application/json") else {}
    return {"status": r.status_code, "repo": body.get("full_name"),
            "has_issues": body.get("has_issues"), "message": body.get("message")}
$$;

CREATE OR REPLACE PROCEDURE KOMPASS_DB.OPS.OPEN_GITHUB_ISSUE(TITLE VARCHAR, BODY VARCHAR)
  RETURNS VARIANT
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.11'
  PACKAGES = ('snowflake-snowpark-python', 'requests')
  HANDLER = 'run'
  EXTERNAL_ACCESS_INTEGRATIONS = (KOMPASS_GITHUB_EAI)
  SECRETS = ('token' = KOMPASS_DB.OPS.GITHUB_TOKEN)
  COMMENT = 'Opens an issue on Kronus4k/kompass with the label kompass-agent; at most 5 a day'
  EXECUTE AS OWNER
AS
$$
import _snowflake, requests

REPO = "Kronus4k/kompass"
DAILY_LIMIT = 5

def log(session, title, status, url, error):
    session.sql(
        "INSERT INTO KOMPASS_DB.OPS.AGENT_ACTIONS (action, caller_role, title, status_code, result_url, error) "
        "SELECT 'open_github_issue', CURRENT_ROLE(), ?, ?, ?, ?",
        params=[title, status, url, error]).collect()

def run(session, title, body):
    title = (title or "").strip()
    body = (body or "").strip()
    if not 5 <= len(title) <= 120:
        return {"opened": False, "error": "title must be 5 to 120 characters"}
    if len(body) > 4000:
        return {"opened": False, "error": "body must be at most 4000 characters"}
    today = session.sql(
        "SELECT COUNT(*) AS n FROM KOMPASS_DB.OPS.AGENT_ACTIONS "
        "WHERE action = 'open_github_issue' AND status_code = 201 "
        "AND action_at >= DATEADD(day, -1, CURRENT_TIMESTAMP())").collect()[0]["N"]
    if today >= DAILY_LIMIT:
        log(session, title, None, None, "daily limit reached")
        return {"opened": False, "error": f"daily limit of {DAILY_LIMIT} issues reached"}
    r = requests.post(
        f"https://api.github.com/repos/{REPO}/issues",
        headers={"Authorization": "Bearer " + _snowflake.get_generic_secret_string("token"),
                 "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"},
        json={"title": title,
              "body": body + "\n\n_Opened by the Kompass ops agent from Snowflake._",
              "labels": ["kompass-agent"]},
        timeout=15)
    data = r.json() if r.content else {}
    url = data.get("html_url")
    log(session, title, r.status_code, url, None if r.status_code == 201 else str(data.get("message")))
    if r.status_code != 201:
        return {"opened": False, "status": r.status_code, "error": data.get("message")}
    return {"opened": True, "number": data.get("number"), "url": url}
$$;

GRANT USAGE ON PROCEDURE KOMPASS_DB.OPS.OPEN_GITHUB_ISSUE(VARCHAR, VARCHAR) TO ROLE DATA_ENGINEER;
