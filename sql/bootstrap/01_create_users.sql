-- ═══════════════════════════════════════════════════════════════════════════
-- 01 — Application users  (run as USERADMIN, once)
-- ═══════════════════════════════════════════════════════════════════════════
-- Creates the users that config/user_roles.csv assigns roles to. The RBAC
-- Terraform stack GRANTS the roles (snowflake_grant_account_role) but does NOT
-- create the users, so they must exist first.
--
-- Role grants are intentionally NOT issued here — that is Terraform's job.
-- DEFAULT_ROLE / DEFAULT_WAREHOUSE are resolved lazily at login.
--
-- DEFAULT_SECONDARY_ROLES = ()  -> no secondary roles at login, so a session's
-- privileges come ONLY from the active role (USE ROLE ...), not the union of every
-- granted role. This is what makes per-role / per-env scoping hold in day-to-day
-- use. Users still HOLD their granted roles and can `USE ROLE <other>` or
-- `USE SECONDARY ROLES ALL` to widen the session on purpose.
--
-- Prereq: an RSA public key per user (docs/getting-started.md Step 1). Paste the
--         body of each rsa_key.pub below — no BEGIN/END lines, no line breaks.
-- ═══════════════════════════════════════════════════════════════════════════

USE ROLE USERADMIN;

-- ── AKASH_PAHILWAN — human developer ─────────────────────────────────────────
CREATE USER IF NOT EXISTS AKASH_PAHILWAN
  TYPE                    = PERSON
  DEFAULT_ROLE            = DEV_DEVELOPER
  DEFAULT_WAREHOUSE       = DEV_WH
  DEFAULT_SECONDARY_ROLES = ()
  COMMENT                 = 'Human developer — Akash Pahilwan';
ALTER USER AKASH_PAHILWAN SET RSA_PUBLIC_KEY = '<PASTE_RSA_PUBLIC_KEY_BODY_ONE_LINE>';
-- Password alternative: ALTER USER AKASH_PAHILWAN SET PASSWORD = '<temp>' MUST_CHANGE_PASSWORD = TRUE;

-- ── PIPELINE_SVC — service account for ETL / tasks ───────────────────────────
CREATE USER IF NOT EXISTS PIPELINE_SVC
  TYPE                    = SERVICE
  DEFAULT_ROLE            = DEV_SVC
  DEFAULT_WAREHOUSE       = DEV_WH
  DEFAULT_SECONDARY_ROLES = ()
  COMMENT                 = 'Pipeline service account — ETL loads and task execution';
ALTER USER PIPELINE_SVC SET RSA_PUBLIC_KEY = '<PASTE_RSA_PUBLIC_KEY_BODY_ONE_LINE>';

-- ── ANALYST_USER — cross-env CNS reader ──────────────────────────────────────
-- Default role MASTER_READER so cross-env CNS read still works with no secondary roles.
CREATE USER IF NOT EXISTS ANALYST_USER
  TYPE                    = PERSON
  DEFAULT_ROLE            = MASTER_READER
  DEFAULT_WAREHOUSE       = DEV_WH
  DEFAULT_SECONDARY_ROLES = ()
  COMMENT                 = 'Analyst — read-only CNS access across environments';
ALTER USER ANALYST_USER SET RSA_PUBLIC_KEY = '<PASTE_RSA_PUBLIC_KEY_BODY_ONE_LINE>';
-- Password alternative: ALTER USER ANALYST_USER SET PASSWORD = '<temp>' MUST_CHANGE_PASSWORD = TRUE;

-- ── Apply to ALREADY-EXISTING users ──────────────────────────────────────────
-- CREATE ... IF NOT EXISTS above does NOT modify users that already exist, so set
-- the secondary-role default explicitly (idempotent; safe to re-run):
ALTER USER AKASH_PAHILWAN SET DEFAULT_SECONDARY_ROLES = ();
ALTER USER PIPELINE_SVC   SET DEFAULT_SECONDARY_ROLES = ();
ALTER USER ANALYST_USER   SET DEFAULT_ROLE = MASTER_READER;
ALTER USER ANALYST_USER   SET DEFAULT_SECONDARY_ROLES = ();

-- Verify
SHOW USERS LIKE '%';   -- expect AKASH_PAHILWAN, PIPELINE_SVC, ANALYST_USER (+ TF_DEPLOYER from step 00)
