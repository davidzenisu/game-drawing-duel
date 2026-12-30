#!/usr/bin/env bash
# Sets up the GitHub environment `release` for the "Android release" workflow:
# only main may use it, each run waits for your approval, and it knows where
# the upload key is. Can be run again. See the release
# guide: https://github.com/davidzenisu/iac-tf/blob/main/docs/android-release.md
#
# Needs the Azure CLI and the GitHub CLI, both signed in, after Terraform
# (iac-tf) has created the release Key Vault.
set -euo pipefail

repo="${REPO:-davidzenisu/game-drawing-duel}"
group="${RESOURCE_GROUP:-rg-drawing-duel}"
identity="${IDENTITY:-id-drawing-duel-release}"

client_id=$(az identity show --resource-group "$group" --name "$identity" --query clientId -o tsv)
vault=$(az keyvault list --resource-group "$group" --query "[?starts_with(name, 'kvr-')].name" -o tsv)
if [ -z "$client_id" ] || [ "$(wc -w <<< "$vault")" != 1 ]; then
  echo "No release identity or no single release Key Vault (kvr-…) in $group: has iac-tf been applied?" >&2
  exit 1
fi
reviewer=$(gh api user --jq .id)

gh api --method PUT "repos/$repo/environments/release" --input - > /dev/null <<JSON
{
  "reviewers": [{ "type": "User", "id": $reviewer }],
  "deployment_branch_policy": { "protected_branches": false, "custom_branch_policies": true }
}
JSON

policies="repos/$repo/environments/release/deployment-branch-policies"
if ! gh api "$policies" --jq '.branch_policies[].name' | grep -qx main; then
  gh api --method POST "$policies" -f name=main > /dev/null
fi

gh variable set AZURE_RELEASE_CLIENT_ID --repo "$repo" --env release --body "$client_id"
gh variable set AZURE_RELEASE_KEY_VAULT_NAME --repo "$repo" --env release --body "$vault"

echo "The environment 'release' of $repo is ready:"
gh api "repos/$repo/environments/release" \
  --jq '.protection_rules[] | "- " + .type + ": " + ([.reviewers[]?.reviewer.login] | join(", "))'
gh variable list --repo "$repo" --env release
