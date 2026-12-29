#!/usr/bin/env bash
# Creates the two groups and six test users in Entra ID. Run it in Azure Cloud Shell (Bash).
# Safe to run again: whatever already exists is skipped. No password is stored in this file.
set -euo pipefail
DOMAIN=gcpcloudhub.in

# first name | last name (also the role) | group
USERS="Arjun|Admin|shop-admins
Rahul|Admin|shop-admins
Neha|Viewer|shop-viewers
Priya|Viewer|shop-viewers
Amit|Viewer|shop-viewers
Kavya|Viewer|shop-viewers"

read -rsp "Temporary password for the new users (8+ characters, upper, lower and number): " PASSWORD; echo
[ "${#PASSWORD}" -ge 8 ] || { echo "Too short."; exit 1; }

for g in shop-admins shop-viewers; do
  id=$(az ad group list --filter "displayName eq '$g'" --query "[0].id" -o tsv)
  if [ -z "$id" ]; then
    az ad group create --display-name "$g" --mail-nickname "$g" -o none
    echo "group $g: created"
  else
    echo "group $g: already there"
  fi
done

while IFS='|' read -r first last group; do
  alias="${first,,}.${last,,}"
  upn="$alias@$DOMAIN"
  if id=$(az ad user show --id "$upn" --query id -o tsv 2>/dev/null </dev/null); then
    echo "user $upn: already there"
  else
    body=$(jq -n --arg first "$first" --arg last "$last" --arg alias "$alias" --arg upn "$upn" --arg pw "$PASSWORD" \
      '{accountEnabled:true, displayName:($first+" "+$last), givenName:$first, surname:$last, mailNickname:$alias,
        userPrincipalName:$upn, passwordProfile:{password:$pw, forceChangePasswordNextSignIn:true}}')
    id=$(az rest --method post --url https://graph.microsoft.com/v1.0/users \
      --headers Content-Type=application/json --body "$body" --query id -o tsv </dev/null)
    echo "user $upn: created"
  fi
  if [ "$(az ad group member check --group "$group" --member-id "$id" --query value -o tsv </dev/null)" != true ]; then
    az ad group member add --group "$group" --member-id "$id" </dev/null
    echo "  added to $group"
  fi
done <<<"$USERS"

echo
for g in shop-admins shop-viewers; do
  echo "$g:"
  az ad group member list --group "$g" --query "[].userPrincipalName" -o tsv
done
