#!/usr/bin/env bash
#
# create_state_backend.sh — provision the Azure Blob backend for Terraform state.
#
# The manual, run-once Azure counterpart to sql/bootstrap/ (which bootstraps
# Snowflake). Creates the resource group, storage account, and container that
# both backend.tf files point at, then stashes the access key for Terraform.
#
# Prereqs: az CLI logged in (`az login`) on the target subscription.
# Idempotent: safe to re-run; existing resources are left as-is.
#
# Names default to what backend.tf expects; override via env vars if needed.
# The storage account name must be GLOBALLY unique — if 'snowopstfstate' is
# taken, set SA=<something-unique> here AND in both backend.tf files.
set -euo pipefail

RG="${RG:-snowops-tfstate-rg}"
SA="${SA:-snowopstfstate}"
CT="${CT:-tfstate}"
LOC="${LOC:-centralindia}"

echo "Resource group : $RG"
echo "Storage account: $SA"
echo "Container      : $CT"
echo "Location       : $LOC"
echo

# The Storage resource provider must be registered on the subscription.
if [[ "$(az provider show --namespace Microsoft.Storage --query registrationState -o tsv)" != "Registered" ]]; then
  echo "Registering Microsoft.Storage provider (one-time, ~1 min)..."
  az provider register --namespace Microsoft.Storage --wait
fi

az group create --name "$RG" --location "$LOC" -o none

az storage account create \
  --name "$SA" \
  --resource-group "$RG" \
  --location "$LOC" \
  --sku Standard_LRS \
  --kind StorageV2 \
  --min-tls-version TLS1_2 \
  --allow-blob-public-access false \
  -o none

KEY="$(az storage account keys list --account-name "$SA" --resource-group "$RG" --query '[0].value' -o tsv)"

az storage container create --name "$CT" --account-name "$SA" --account-key "$KEY" -o none

# Stash the key where Terraform (and .gitignore) expect it. keys/ is git-ignored.
mkdir -p keys
printf '%s' "$KEY" > keys/arm_access_key
echo "Done. Access key written to keys/arm_access_key (git-ignored)."
echo
echo "Use it locally:   export ARM_ACCESS_KEY=\$(cat keys/arm_access_key)"
echo "Add to GitHub as the secret AZ_STA_ACCESS_KEY (see .github/workflows/*.yml)."
