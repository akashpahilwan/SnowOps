"""
sync_config.py — Convert config/ CSV or Excel files into resources/infrastructure/ JSON manifests.

Supported input formats:
  CSV  (stdlib, no extra dependencies):  config/databases.csv, warehouses.csv, roles.csv,
                                         user_roles.csv, storage_integrations.csv,
                                         network_rules.csv, external_access_integrations.csv
  Excel (requires openpyxl):             config/snowops_config.xlsx
                                         Sheets: Databases, Warehouses, Roles, UserRoles,
                                                 StorageIntegrations, NetworkRules,
                                                 ExternalAccessIntegrations

Column reference
  databases.csv                 : key | name | comment | is_active
  warehouses.csv                : key | name | size | auto_suspend | comment | is_active
  roles.csv                     : key | name | comment | database | warehouse | grant_template
                                  | schemas (pipe-separated) | inherits_from (pipe-separated)
                                  | is_active
  user_roles.csv                : key | username | role_name | is_active
  storage_integrations.csv      : key | name | provider | azure_tenant_id
                                  | allowed_locations (pipe-separated)
                                  | granted_to_roles (pipe-separated) | comment | is_active
  network_rules.csv             : key | name | database | schema | type | mode
                                  | value_list (pipe-separated) | comment | is_active
  external_access_integrations  : key | name | allowed_network_rules (pipe-separated)
                                  | granted_to_roles (pipe-separated) | comment | is_active

Usage:
  python sync_config.py              # auto-detect CSV or Excel
  python sync_config.py --csv        # force CSV
  python sync_config.py --excel      # force Excel (requires openpyxl)
  python sync_config.py --dry-run    # print JSON without writing
"""

import argparse
import csv
import json
import os
import sys

INFRA_DIR = os.path.join("resources", "infrastructure")
CONFIG_DIR = "config"
EXCEL_FILE = os.path.join(CONFIG_DIR, "snowops_config.xlsx")


# ── Parsers ───────────────────────────────────────────────────────────────────

def _str_to_bool(val: str) -> bool:
    return str(val).strip().lower() in ("true", "1", "yes")


def _split_pipe(val: str) -> list:
    """Parse pipe-separated field, returning empty list for blank cells."""
    val = str(val).strip()
    return [x.strip() for x in val.split("|") if x.strip()] if val else []


def parse_databases_rows(rows: list[dict]) -> dict:
    result = {}
    for row in rows:
        key = row["key"].strip()
        result[key] = {
            "name": row["name"].strip().upper(),
            "schemas": ["RAW", "STAGING", "ITG", "EDW", "CNS"],
            "comment": row["comment"].strip(),
            "is_active": _str_to_bool(row["is_active"]),
        }
    return result


def parse_warehouses_rows(rows: list[dict]) -> dict:
    result = {}
    for row in rows:
        key = row["key"].strip()
        result[key] = {
            "name": row["name"].strip().upper(),
            "size": row["size"].strip().upper(),
            "auto_suspend": int(row["auto_suspend"]),
            "comment": row["comment"].strip(),
            "is_active": _str_to_bool(row["is_active"]),
        }
    return result


def parse_roles_rows(rows: list[dict]) -> dict:
    result = {}
    for row in rows:
        key = row["key"].strip()
        result[key] = {
            "name": row["name"].strip().upper(),
            "comment": row["comment"].strip(),
            "database": row["database"].strip().upper(),
            "warehouse": row["warehouse"].strip().upper(),
            "grant_template": row["grant_template"].strip().upper(),
            "schemas": [s.upper() for s in _split_pipe(row.get("schemas", ""))],
            "inherits_from": [r.upper() for r in _split_pipe(row.get("inherits_from", ""))],
            "is_active": _str_to_bool(row["is_active"]),
        }
    return result


def parse_user_roles_rows(rows: list[dict]) -> dict:
    result = {}
    for row in rows:
        key = row["key"].strip()
        result[key] = {
            "username":  row["username"].strip().upper(),
            "role_name": row["role_name"].strip().upper(),
            "is_active": _str_to_bool(row["is_active"]),
        }
    return result


def parse_storage_integrations_rows(rows: list[dict]) -> dict:
    result = {}
    for row in rows:
        key = row["key"].strip()
        result[key] = {
            "name":             row["name"].strip().upper(),
            "provider":         row["provider"].strip().upper(),
            "azure_tenant_id":  row.get("azure_tenant_id", "").strip(),
            "allowed_locations": _split_pipe(row.get("allowed_locations", "")),
            "granted_to_roles": [r.upper() for r in _split_pipe(row.get("granted_to_roles", ""))],
            "comment":          row["comment"].strip(),
            "is_active":        _str_to_bool(row["is_active"]),
        }
    return result


def parse_network_rules_rows(rows: list[dict]) -> dict:
    result = {}
    for row in rows:
        key = row["key"].strip()
        result[key] = {
            "name":       row["name"].strip().upper(),
            "database":   row["database"].strip().upper(),
            "schema":     row["schema"].strip().upper(),
            "type":       row["type"].strip().upper(),
            "mode":       row["mode"].strip().upper(),
            "value_list": _split_pipe(row.get("value_list", "")),
            "comment":    row["comment"].strip(),
            "is_active":  _str_to_bool(row["is_active"]),
        }
    return result


def parse_external_access_integrations_rows(rows: list[dict]) -> dict:
    result = {}
    for row in rows:
        key = row["key"].strip()
        result[key] = {
            "name":                  row["name"].strip().upper(),
            "allowed_network_rules": _split_pipe(row.get("allowed_network_rules", "")),
            "granted_to_roles":      [r.upper() for r in _split_pipe(row.get("granted_to_roles", ""))],
            "comment":               row["comment"].strip(),
            "is_active":             _str_to_bool(row["is_active"]),
        }
    return result


# ── CSV reader ────────────────────────────────────────────────────────────────

def load_csv(filename: str) -> list[dict]:
    path = os.path.join(CONFIG_DIR, filename)
    if not os.path.exists(path):
        sys.exit(f"Error: {path} not found")
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def load_from_csv() -> tuple:
    databases                    = parse_databases_rows(load_csv("databases.csv"))
    warehouses                   = parse_warehouses_rows(load_csv("warehouses.csv"))
    roles                        = parse_roles_rows(load_csv("roles.csv"))
    user_roles                   = parse_user_roles_rows(load_csv("user_roles.csv"))
    storage_integrations         = parse_storage_integrations_rows(load_csv("storage_integrations.csv"))
    network_rules                = parse_network_rules_rows(load_csv("network_rules.csv"))
    external_access_integrations = parse_external_access_integrations_rows(load_csv("external_access_integrations.csv"))
    return databases, warehouses, roles, user_roles, storage_integrations, network_rules, external_access_integrations


# ── Excel reader ──────────────────────────────────────────────────────────────

def load_from_excel() -> tuple:
    try:
        import openpyxl
    except ImportError:
        sys.exit("Error: openpyxl not installed. Run: pip install openpyxl")

    if not os.path.exists(EXCEL_FILE):
        sys.exit(f"Error: {EXCEL_FILE} not found")

    wb = openpyxl.load_workbook(EXCEL_FILE, data_only=True)

    def sheet_to_rows(sheet_name: str) -> list[dict]:
        ws = wb[sheet_name]
        rows = list(ws.iter_rows(values_only=True))
        headers = [str(h).strip() for h in rows[0]]
        return [
            {headers[i]: (str(cell) if cell is not None else "") for i, cell in enumerate(row)}
            for row in rows[1:]
            if any(cell is not None for cell in row)
        ]

    databases                    = parse_databases_rows(sheet_to_rows("Databases"))
    warehouses                   = parse_warehouses_rows(sheet_to_rows("Warehouses"))
    roles                        = parse_roles_rows(sheet_to_rows("Roles"))
    user_roles                   = parse_user_roles_rows(sheet_to_rows("UserRoles"))
    storage_integrations         = parse_storage_integrations_rows(sheet_to_rows("StorageIntegrations"))
    network_rules                = parse_network_rules_rows(sheet_to_rows("NetworkRules"))
    external_access_integrations = parse_external_access_integrations_rows(sheet_to_rows("ExternalAccessIntegrations"))
    return databases, warehouses, roles, user_roles, storage_integrations, network_rules, external_access_integrations


# ── Writer ────────────────────────────────────────────────────────────────────

def write_manifest(filename: str, key: str, data: dict, dry_run: bool) -> None:
    payload = json.dumps({key: data}, indent=2)
    path = os.path.join(INFRA_DIR, filename)
    if dry_run:
        print(f"\n{'─' * 60}")
        print(f"[dry-run] {path}")
        print(payload)
    else:
        os.makedirs(INFRA_DIR, exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(payload + "\n")
        print(f"Written  {path}  ({len(data)} entries)")


# ── Entry point ───────────────────────────────────────────────────────────────

def main() -> None:
    # Box-drawing chars in our output crash on Windows' default cp1252 console.
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except (AttributeError, ValueError):
        pass

    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--csv",   action="store_true", help="Force CSV input")
    source.add_argument("--excel", action="store_true", help="Force Excel input (requires openpyxl)")
    parser.add_argument("--dry-run", action="store_true", help="Print JSON without writing files")
    args = parser.parse_args()

    if args.excel:
        databases, warehouses, roles, user_roles, storage_integrations, network_rules, external_access_integrations = load_from_excel()
        source_label = EXCEL_FILE
    elif args.csv or not os.path.exists(EXCEL_FILE):
        databases, warehouses, roles, user_roles, storage_integrations, network_rules, external_access_integrations = load_from_csv()
        source_label = f"{CONFIG_DIR}/*.csv"
    else:
        databases, warehouses, roles, user_roles, storage_integrations, network_rules, external_access_integrations = load_from_excel()
        source_label = EXCEL_FILE

    print(f"Source: {source_label}")
    write_manifest("databases.json",                    "databases",                    databases,                    args.dry_run)
    write_manifest("warehouses.json",                   "warehouses",                   warehouses,                   args.dry_run)
    write_manifest("roles.json",                        "roles",                        roles,                        args.dry_run)
    write_manifest("user_roles.json",                   "user_roles",                   user_roles,                   args.dry_run)
    write_manifest("storage_integrations.json",         "storage_integrations",         storage_integrations,         args.dry_run)
    write_manifest("network_rules.json",                "network_rules",                network_rules,                args.dry_run)
    write_manifest("external_access_integrations.json", "external_access_integrations", external_access_integrations, args.dry_run)

    if not args.dry_run:
        print("\nDone — commit the updated JSON manifests and push to trigger Terraform.")


if __name__ == "__main__":
    main()
