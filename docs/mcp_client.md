# Using Kompass from an MCP client

## Fastest demo: Snowsight (no tokens)

1. Snowsight → **AI & ML → Agents** → `KOMPASS_DB.SERVE.KOMPASS_NORTE`.
2. Ask: *"Why are Norte customers unhappy with deliveries? Show what they say."*
3. Run as `ANALYST_NORTE` after `snowflake/setup/01_people_access.sql`: the answer covers Norte only.

## Claude (recommended): OAuth sign-in, no token

Tested 2026-12-08: Claude signed in with Snowflake OAuth as `ANALYST_NORTE` and answered the Norte
delivery question with figures and quotes, Norte only.

1. Run [snowflake/setup/04_mcp_oauth.sql](../snowflake/setup/04_mcp_oauth.sql) as ACCOUNTADMIN.
2. Claude → Settings → Plugins → add a custom connector. Server URL: the endpoint below (host in
   lowercase, with `https://`). Claude detects OAuth; choose "Your own OAuth client" and paste the
   client ID and secret.
3. Connect and sign in. The session runs as your **default role**: it must have USAGE on
   `KOMPASS_MCP` (the setup file sets `ANALYST_NORTE`). With a role that has none, sign-in succeeds
   and the connection then fails.

Refresh tokens last one day, so access lapses on its own after a demo.

## Any MCP client with a short-lived token (fallback)

Endpoint: your account URL (Snowsight → your name → Account → copy the account URL; use hyphens, never underscores, in its host) followed by the MCP path:

```
<account URL>/api/v2/databases/KOMPASS_DB/schemas/SERVE/mcp-servers/KOMPASS_MCP
```

For a short demo, a programmatic access token (PAT) restricted to one analyst role, expiring in a day:

```sql
USE ROLE SECURITYADMIN;
GRANT ROLE ANALYST_NORTE TO USER <your_user>;
USE ROLE ACCOUNTADMIN;
ALTER USER <your_user> ADD PROGRAMMATIC ACCESS TOKEN KOMPASS_DEMO
  ROLE_RESTRICTION = 'ANALYST_NORTE' DAYS_TO_EXPIRY = 1;
-- Copy the token once; it is not shown again. Remove after the demo:
-- ALTER USER <your_user> REMOVE PROGRAMMATIC ACCESS TOKEN KOMPASS_DEMO;
```

Claude Desktop → Settings → Developer → Edit config (`claude_desktop_config.json`):

```json
{
  "mcpServers": {
    "kompass": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "<endpoint above>", "--header", "Authorization:Bearer ${KOMPASS_PAT}"],
      "env": { "KOMPASS_PAT": "<token>" }
    }
  }
}
```

Restart Claude Desktop; the tools `kompass_norte` (and the other markets, refused for this role) appear.

Notes:
- The token's role decides everything: `ANALYST_NORTE` can run `kompass_norte` only.
- Snowflake recommends OAuth over hardcoded tokens for anything beyond a demo, and the least-privileged role for any PAT.
- If the PAT is refused, your account may require a network policy for PATs; use the Snowsight demo instead.
