# Using Kompass from an MCP client

## Fastest demo: Snowsight (no tokens)

1. Snowsight → **AI & ML → Agents** → `KOMPASS_DB.SERVE.KOMPASS_NORTE`.
2. Ask: *"Why are Norte customers unhappy with deliveries? Show what they say."*
3. Run as `ANALYST_NORTE` after `snowflake/setup/01_people_access.sql`: the answer covers Norte only.

## Claude Desktop (or any MCP client) over the managed MCP server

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
