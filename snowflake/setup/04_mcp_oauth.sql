-- OAuth sign-in for MCP clients (Claude custom connector) instead of a demo token. Run once as ACCOUNTADMIN.
-- Claude: Settings -> Plugins -> add custom connector, server URL
--   <account URL, lowercase, hyphens>/api/v2/databases/KOMPASS_DB/schemas/SERVE/mcp-servers/KOMPASS_MCP
-- Sign-in method OAuth (detected), "Your own OAuth client": client ID and secret from the query below.
USE ROLE ACCOUNTADMIN;
CREATE SECURITY INTEGRATION IF NOT EXISTS KOMPASS_MCP_OAUTH
  TYPE = OAUTH
  OAUTH_CLIENT = CUSTOM
  OAUTH_CLIENT_TYPE = 'CONFIDENTIAL'
  OAUTH_REDIRECT_URI = 'https://claude.ai/api/mcp/auth_callback'
  OAUTH_ISSUE_REFRESH_TOKENS = TRUE
  OAUTH_REFRESH_TOKEN_VALIDITY = 86400
  ENABLED = TRUE
  COMMENT = 'Kompass MCP server: Claude sign-in with Snowflake OAuth';

-- The client requests no role, so the session uses the user's DEFAULT_ROLE. It must be a role
-- with USAGE on the MCP server (an analyst role, EXEC or PRODUCT_OWNER): DATA_ENGINEER has none,
-- and the connection then fails after a successful sign-in.
USE ROLE SECURITYADMIN;
GRANT ROLE ANALYST_NORTE TO USER <your_user>;
USE ROLE ACCOUNTADMIN;
ALTER USER <your_user> SET DEFAULT_ROLE = ANALYST_NORTE;  -- note the old value to restore it

-- Client ID and secret, one per column. Copy them into the connector; never into a file or chat.
WITH s AS (SELECT PARSE_JSON(SYSTEM$SHOW_OAUTH_CLIENT_SECRETS('KOMPASS_MCP_OAUTH')) AS j)
SELECT j:OAUTH_CLIENT_ID::STRING AS client_id, j:OAUTH_CLIENT_SECRET::STRING AS client_secret FROM s;
