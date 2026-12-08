-- REST tool setup: lets Kompass open GitHub issues on Kronus4k/kompass only.
-- Run once in Snowsight, Run All. Replace PASTE_TOKEN_HERE first, in Snowsight only.
-- Never paste the token into chat, a file in the repo, or a commit.

USE ROLE KOMPASS_DEPLOYER;

-- 1. Only api.github.com may be reached.
CREATE NETWORK RULE IF NOT EXISTS KOMPASS_DB.OPS.GITHUB_API_RULE
  MODE = EGRESS TYPE = HOST_PORT VALUE_LIST = ('api.github.com:443')
  COMMENT = 'Kompass REST tool: GitHub API only';

-- 2. The token, stored encrypted. Nobody can read it back, only use it.
CREATE OR REPLACE SECRET KOMPASS_DB.OPS.GITHUB_TOKEN
  TYPE = GENERIC_STRING
  SECRET_STRING = 'PASTE_TOKEN_HERE'
  COMMENT = 'Fine-grained GitHub token: kompass repo, Issues read and write';

-- 3. The integration ties rule and secret together (needs an admin).
USE ROLE ACCOUNTADMIN;
CREATE EXTERNAL ACCESS INTEGRATION IF NOT EXISTS KOMPASS_GITHUB_EAI
  ALLOWED_NETWORK_RULES = (KOMPASS_DB.OPS.GITHUB_API_RULE)
  ALLOWED_AUTHENTICATION_SECRETS = (KOMPASS_DB.OPS.GITHUB_TOKEN)
  ENABLED = TRUE
  COMMENT = 'Kompass REST tool';
GRANT USAGE ON INTEGRATION KOMPASS_GITHUB_EAI TO ROLE KOMPASS_DEPLOYER;

-- Check: expect one row, KOMPASS_GITHUB_EAI, enabled = true.
SHOW INTEGRATIONS LIKE 'KOMPASS_GITHUB_EAI';
