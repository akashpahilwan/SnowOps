-- ═══════════════════════════════════════════════════════════════════════════
-- 00 — Deployer service account  (run as ACCOUNTADMIN, once)
-- ═══════════════════════════════════════════════════════════════════════════
-- Creates TF_DEPLOYER, the JWT key-pair service account Terraform and
-- deploy_tasks.py authenticate as. This MUST exist before the first
-- `terraform apply` because the provider connects as TF_DEPLOYER / SYSADMIN.
--
-- Prereq: generate a key pair (docs/getting-started.md Step 1) and paste the
--         body of rsa_key.pub below — no BEGIN/END lines, no line breaks.
-- ═══════════════════════════════════════════════════════════════════════════

USE ROLE USERADMIN;

-- TYPE = SERVICE  → key-pair / OAuth only, no password, no UI login, no MFA.
-- Drop the TYPE line if your account edition doesn't support service users.
CREATE USER IF NOT EXISTS TF_DEPLOYER
  TYPE              = SERVICE
  DEFAULT_ROLE      = SYSADMIN
  DEFAULT_WAREHOUSE = DEV_WH
  COMMENT           = 'Terraform + deploy_tasks.py deployment service account';

-- Register the RSA public key (re-runnable: SET overwrites the existing key).
ALTER USER TF_DEPLOYER SET RSA_PUBLIC_KEY = '<PASTE_RSA_PUBLIC_KEY_BODY_ONE_LINE>';

-- SYSADMIN grant — this is what unblocks the first Terraform apply.
USE ROLE SECURITYADMIN;
GRANT ROLE SYSADMIN TO USER TF_DEPLOYER;

-- SnowOps runs every deploy as SYSADMIN. Several operations it performs are
-- ACCOUNTADMIN-level by default, so grant them to SYSADMIN up front to make the
-- single-role model work:
--   CREATE INTEGRATION -> storage + external access integrations
--   CREATE ROLE        -> the RBAC account roles
--   MANAGE GRANTS      -> present + FUTURE object grants (e.g. future stages)
--   EXECUTE TASK       -> resume tasks (deploy_tasks.py); WITH GRANT OPTION so SYSADMIN
--                         can re-grant it to the developer roles (MANAGE GRANTS does NOT
--                         cover granting account-level/global privileges).
USE ROLE ACCOUNTADMIN;
GRANT CREATE INTEGRATION ON ACCOUNT TO ROLE SYSADMIN;
GRANT CREATE ROLE        ON ACCOUNT TO ROLE SYSADMIN;
GRANT MANAGE GRANTS      ON ACCOUNT TO ROLE SYSADMIN;
GRANT EXECUTE TASK       ON ACCOUNT TO ROLE SYSADMIN WITH GRANT OPTION;

-- Verify
DESC USER TF_DEPLOYER;              -- RSA_PUBLIC_KEY_FP should be a SHA256 fingerprint
SHOW GRANTS TO USER TF_DEPLOYER;    -- expect SYSADMIN
