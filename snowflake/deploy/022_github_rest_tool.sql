-- REST tool as an outbox (K1.19). Trial accounts cannot use external access integrations, so
-- Snowflake never calls GitHub itself: an agent tool queues the request here, and the
-- issue-outbox workflow in GitHub Actions opens the issue through the GitHub REST API with the
-- workflow's own short-lived token. No personal token is stored anywhere.
-- Guardrails in code, not in the prompt: length limits, at most 5 requests a day, one fixed
-- repository (in the workflow), a label on every issue, and every request kept with its result.

CREATE TABLE IF NOT EXISTS KOMPASS_DB.OPS.ISSUE_OUTBOX (
  request_id    NUMBER AUTOINCREMENT START 1 INCREMENT 1,
  requested_at  TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP(),
  requested_by  VARCHAR,
  title         VARCHAR,
  body          VARCHAR,
  status        VARCHAR DEFAULT 'pending',   -- pending, opened, failed
  issue_url     VARCHAR,
  error         VARCHAR,
  processed_at  TIMESTAMP_LTZ
) COMMENT = 'GitHub issues requested by Kompass agents; opened by the issue-outbox workflow';

CREATE OR REPLACE PROCEDURE KOMPASS_DB.OPS.REQUEST_GITHUB_ISSUE(TITLE VARCHAR, BODY VARCHAR)
  RETURNS VARCHAR
  LANGUAGE SQL
  COMMENT = 'Queues a GitHub issue on the Kompass repo; at most 5 a day; opened by GitHub Actions'
  EXECUTE AS OWNER
AS
$$
DECLARE
  t VARCHAR DEFAULT TRIM(COALESCE(:TITLE, ''));
  b VARCHAR DEFAULT TRIM(COALESCE(:BODY, ''));
  n NUMBER;
BEGIN
  IF (LENGTH(t) < 5 OR LENGTH(t) > 120) THEN
    RETURN 'Not queued: the title must be 5 to 120 characters.';
  END IF;
  IF (LENGTH(b) > 4000) THEN
    RETURN 'Not queued: the body must be at most 4000 characters.';
  END IF;
  n := (SELECT COUNT(*) FROM KOMPASS_DB.OPS.ISSUE_OUTBOX
        WHERE requested_at >= DATEADD(day, -1, CURRENT_TIMESTAMP()));
  IF (n >= 5) THEN
    RETURN 'Not queued: the limit of 5 issue requests a day is reached.';
  END IF;
  INSERT INTO KOMPASS_DB.OPS.ISSUE_OUTBOX (requested_by, title, body)
    VALUES (CURRENT_USER() || ' / ' || CURRENT_ROLE(), :t, :b);
  RETURN 'Queued: the issue "' || t || '" will be opened on the Kompass GitHub repository by the next issue-outbox run.';
END;
$$;

GRANT USAGE ON PROCEDURE KOMPASS_DB.OPS.REQUEST_GITHUB_ISSUE(VARCHAR, VARCHAR) TO ROLE DATA_ENGINEER;
