#!/usr/bin/env bash
#
# create_data_storage.sh — provision the Azure Blob account Snowflake ingests from.
#
# This is the DATA account (AZURE_BLOB_INTEGRATION + the external stages point here),
# separate from the Terraform state account (scripts/create_state_backend.sh).
#
# Prereqs: az CLI logged in. Idempotent: safe to re-run.
#
# After running, complete the one-time Snowflake<->Azure trust so stages can LIST/COPY:
#   1. In Snowflake:  DESC STORAGE INTEGRATION AZURE_BLOB_INTEGRATION;
#      note AZURE_CONSENT_URL and AZURE_MULTI_TENANT_APP_NAME.
#   2. Open AZURE_CONSENT_URL and grant admin consent (creates Snowflake's service principal).
#   3. Assign it access to the account:
#        az role assignment create \
#          --assignee "<AZURE_MULTI_TENANT_APP_NAME prefix>" \
#          --role "Storage Blob Data Contributor" \
#          --scope "$(az storage account show -n snowopssa -g snowops-data-rg --query id -o tsv)"
set -euo pipefail

RG="${RG:-snowops-data-rg}"
SA="${SA:-snowopssa}"
LOC="${LOC:-centralindia}"
CONTAINERS=("raw" "staging")

# Storage account name is GLOBALLY unique; if 'snowopssa' is taken, set SA=<unique>
# here AND in config/storage_integrations.csv + config/stages.csv (then re-run sync_config.py).
az group create --name "$RG" --location "$LOC" -o none
az storage account create --name "$SA" --resource-group "$RG" --location "$LOC" \
  --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 --allow-blob-public-access false -o none

KEY="$(az storage account keys list --account-name "$SA" --resource-group "$RG" --query '[0].value' -o tsv)"
for c in "${CONTAINERS[@]}"; do
  az storage container create --name "$c" --account-name "$SA" --account-key "$KEY" -o none
  echo "container ready: $c"
done
echo "Data storage account '$SA' ready in RG '$RG' ($LOC)."
