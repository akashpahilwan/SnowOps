"""
External Access Integration deployer — same pattern as deploy_tasks.py.

The snowflakedb/snowflake ~> 2.18 provider has no external-access-integration
resource, so (like Tasks) these are deployed with the Snowflake connector instead
of Terraform. Reads resources/infrastructure/external_access_integrations.json,
which sync_config.py generates from config/external_access_integrations.csv.

Run order: AFTER the RBAC Terraform apply — it references the network rules that
stack creates. Auth: JWT key-pair, reusing deploy_tasks.connect(). The connecting
role must hold CREATE INTEGRATION (granted to SYSADMIN in
sql/bootstrap/00_create_deployer_user.sql).

is_active:false  → DROP INTEGRATION on next run.
"""
import json
from pathlib import Path

from deploy_tasks import apply_vars, connect, load_env

INT_JSON = Path("resources/infrastructure/external_access_integrations.json")


def deploy(env: dict):
    integrations = json.loads(apply_vars(INT_JSON.read_text(), env))["external_access_integrations"]
    conn = connect(env)
    cur = conn.cursor()

    print(f"Deploying {len(integrations)} external access integration(s)...")
    for key, cfg in integrations.items():
        name = cfg["name"]

        if not cfg.get("is_active", False):
            print(f"  drop  {name}")
            cur.execute(f"DROP INTEGRATION IF EXISTS {name}")
            continue

        rules   = ", ".join(cfg["allowed_network_rules"])
        comment = cfg.get("comment", "").replace("'", "''")
        print(f"  apply {name}")
        cur.execute(f"""
            CREATE OR REPLACE EXTERNAL ACCESS INTEGRATION {name}
              ALLOWED_NETWORK_RULES = ({rules})
              ENABLED = TRUE
              COMMENT = '{comment}'
        """)
        for role in cfg.get("granted_to_roles", []):
            cur.execute(f"GRANT USAGE ON INTEGRATION {name} TO ROLE {role}")

    cur.close()
    conn.close()
    print("Done.")


if __name__ == "__main__":
    deploy(load_env())
