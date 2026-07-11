"""
Snowflake Task deployer — mirrors the Skyzone pattern.
Reads resources/tasks.json, topologically sorts by predecessors,
then SUSPEND → DROP → CREATE OR REPLACE → RESUME/SUSPEND per task.
Auth: JWT key-pair via snowflake-connector-python.
"""
import json
import os
import re
from pathlib import Path
from cryptography.hazmat.backends import default_backend
from cryptography.hazmat.primitives import serialization
import snowflake.connector

TASKS_JSON = Path("resources/tasks.json")
TASKS_DIR  = Path("resources/tasks")


def load_env() -> dict:
    fallback = json.loads(Path("resources/env.json").read_text()) if Path("resources/env.json").exists() else {}
    return {**fallback, **os.environ}


def apply_vars(text: str, env: dict) -> str:
    return re.sub(r"\$\{(\w+)\}", lambda m: env.get(m.group(1), m.group(0)), text)


def load_private_key(pem: str, passphrase: str | None):
    pem_bytes = pem.encode() if isinstance(pem, str) else pem
    phrase = passphrase.encode() if passphrase else None
    key = serialization.load_pem_private_key(pem_bytes, password=phrase, backend=default_backend())
    return key.private_bytes(
        encoding=serialization.Encoding.DER,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )


def topo_sort(tasks: dict) -> list:
    visited, order = set(), []

    def visit(name):
        if name in visited:
            return
        visited.add(name)
        for pred in tasks.get(name, {}).get("predecessors", []):
            visit(pred)
        order.append(name)

    for name in tasks:
        visit(name)
    return order


def connect(env: dict):
    private_key_der = load_private_key(
        env["SF_PRIVATE_KEY"],
        env.get("SF_PRIVATE_KEY_PASSPHRASE", ""),
    )
    return snowflake.connector.connect(
        account=f"{env['SF_ORGANIZATION_NAME']}-{env['SF_ACCOUNT_NAME']}",
        user=env["SF_USERNAME"],
        private_key=private_key_der,
        role=env["SF_ROLE"],
        warehouse=env["SF_WAREHOUSE"],
    )


def deploy(env: dict):
    sf_env    = env.get("SF_ENV", "DEV").lower()
    env_db    = f"{sf_env.upper()}_DB"                            # target DB derived from SF_ENV
    env_wh    = env.get("SF_WAREHOUSE") or f"{sf_env.upper()}_WH"
    tasks_raw = json.loads(apply_vars(TASKS_JSON.read_text(), env))
    tasks     = {k: v for k, v in tasks_raw["tasks"].items() if v.get("is_active", False)}

    ordered = topo_sort(tasks)
    conn    = connect(env)
    cur     = conn.cursor()

    print(f"Deploying {len(tasks)} task(s) to {sf_env.upper()}...")

    for key in ordered:
        t        = tasks[key]
        db       = apply_vars(t["database"], env).replace("DEV_DB", env_db)
        schema   = apply_vars(t["schema"], env)
        name     = t["name"]
        wh       = apply_vars(t.get("warehouse", env.get("SF_WAREHOUSE", "")), env).replace("DEV_WH", env_wh)
        sql_body = apply_vars((TASKS_DIR / t["path"]).read_text(), env).replace("DEV_DB", env_db)
        fqn      = f"{db}.{schema}.{name}"

        schedule_clause = (
            f"SCHEDULE = '{t['schedule']}'" if "schedule" in t
            else f"AFTER {db}.{schema}.{t['predecessors'][0]}"
        )
        wh_clause = f"WAREHOUSE = {wh}" if wh else "USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'"

        print(f"  -> {fqn}")
        cur.execute(f"ALTER TASK IF EXISTS {fqn} SUSPEND")
        cur.execute(f"DROP TASK IF EXISTS {fqn}")
        cur.execute(f"""
            CREATE OR REPLACE TASK {fqn}
              {wh_clause}
              {schedule_clause}
            AS
            {sql_body}
        """)

        suspend_key = f"suspend_{sf_env}"
        if t.get(suspend_key, True):
            cur.execute(f"ALTER TASK {fqn} SUSPEND")
        else:
            cur.execute(f"ALTER TASK {fqn} RESUME")

    cur.close()
    conn.close()
    print("Done.")


if __name__ == "__main__":
    deploy(load_env())
