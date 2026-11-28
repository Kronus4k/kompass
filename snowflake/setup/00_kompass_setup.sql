-- Kompass setup: database KOMPASS_DB owned by KOMPASS_DEPLOYER, and the CI service user SVC_KOMPASS.
-- Kompass only reads Slussen (ECOM_DB Bronze and Gold); everything it builds lives in KOMPASS_DB,
-- so Slussen's objects and results stay untouched, and rollback is DROP DATABASE KOMPASS_DB.
-- Analysts get nothing in KOMPASS_DB until RAP_MARKET is attached to its tables (PLATFORM_ADMIN).
-- Runs as: USERADMIN, SYSADMIN, SECURITYADMIN, ACCOUNTADMIN, PLATFORM_ADMIN. Run with Run All. Rerun: safe.
-- Public key: generate with scripts\bootstrap\01_keypair.cmd, then run
--   ALTER USER SVC_KOMPASS SET RSA_PUBLIC_KEY = '<key without header lines>' as USERADMIN
--   and compare DESC USER's RSA_PUBLIC_KEY_FP with the fingerprint the script prints.

USE ROLE USERADMIN;

CREATE ROLE IF NOT EXISTS KOMPASS_DEPLOYER
  COMMENT = 'Owns KOMPASS_DB; GitHub Actions deploys and evaluates Kompass as this role';

CREATE USER IF NOT EXISTS SVC_KOMPASS
  TYPE = SERVICE
  DEFAULT_ROLE = KOMPASS_DEPLOYER
  DEFAULT_WAREHOUSE = TRANSFORM_WH
  COMMENT = 'Kompass CI: deploys and evals from GitHub Actions; key-pair login only';

-- New users get secondary roles ALL by default; CI must see exactly what one role sees,
-- so the market-isolation evals are honest.
ALTER USER SVC_KOMPASS SET
  TYPE = SERVICE
  DEFAULT_ROLE = KOMPASS_DEPLOYER
  DEFAULT_WAREHOUSE = TRANSFORM_WH
  DEFAULT_SECONDARY_ROLES = ()
  TIMEZONE = 'UTC';

USE ROLE SYSADMIN;

CREATE DATABASE IF NOT EXISTS KOMPASS_DB
  COMMENT = 'Kompass: agentic AI over Slussen data (review enrichment, Cortex Search, agent, MCP, evals)';

USE ROLE SECURITYADMIN;

GRANT ROLE KOMPASS_DEPLOYER TO ROLE SYSADMIN;
GRANT ROLE KOMPASS_DEPLOYER TO USER SVC_KOMPASS;
GRANT OWNERSHIP ON DATABASE KOMPASS_DB TO ROLE KOMPASS_DEPLOYER COPY CURRENT GRANTS;

-- Reads from Slussen: raw reviews in Bronze, the star schema in Gold (PII stays masked there).
GRANT ROLE BRONZE_READ TO ROLE KOMPASS_DEPLOYER;
GRANT ROLE GOLD_READ TO ROLE KOMPASS_DEPLOYER;
GRANT ROLE WH_TRANSFORM_USAGE TO ROLE KOMPASS_DEPLOYER;
GRANT ROLE CORTEX_USER_ROLE TO ROLE KOMPASS_DEPLOYER;

-- Evals switch to these roles (USE ROLE) to prove market isolation.
GRANT ROLE ANALYST_NORTE TO USER SVC_KOMPASS;
GRANT ROLE ANALYST_SUDESTE TO USER SVC_KOMPASS;

-- Read-only account usage (AI credits per query, metering): the cost gate before the full
-- enrichment run and the monitoring views read these. Only ACCOUNTADMIN can grant it.
USE ROLE ACCOUNTADMIN;
GRANT DATABASE ROLE SNOWFLAKE.USAGE_VIEWER TO ROLE KOMPASS_DEPLOYER;

-- RAP_MARKET hides every Gold row from a role that is not in MARKET_ACCESS.
USE ROLE PLATFORM_ADMIN;
USE WAREHOUSE TRANSFORM_WH;

MERGE INTO ECOM_DB.GOVERNANCE.MARKET_ACCESS t
USING (SELECT 'KOMPASS_DEPLOYER' AS role_name, 'ALL' AS market_code,
              'Kompass owner, builds review marts from all markets' AS note) s
ON t.role_name = s.role_name AND t.market_code = s.market_code
WHEN NOT MATCHED THEN INSERT (role_name, market_code, note) VALUES (s.role_name, s.market_code, s.note);

-- Checks: KOMPASS_DB owned by KOMPASS_DEPLOYER; one MARKET_ACCESS row.
SHOW DATABASES LIKE 'KOMPASS_DB';
SELECT * FROM ECOM_DB.GOVERNANCE.MARKET_ACCESS WHERE role_name = 'KOMPASS_DEPLOYER';
