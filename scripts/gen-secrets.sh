#!/usr/bin/env bash
# Generates random secrets and stores them in an ansible-vault encrypted file.
# Nothing secret is ever written in clear text inside the repository.
set -euo pipefail

cd "$(dirname "$0")/.."

VAULT_FILE="inventory/group_vars/all/vault.yml"
PASS_FILE="${VAULT_PASS_FILE:-.vault_pass}"

command -v ansible-vault >/dev/null 2>&1 || {
    echo "ansible-vault not found: install Ansible first (pip install ansible)." >&2
    exit 1
}

if [[ -f "$VAULT_FILE" ]]; then
    echo "$VAULT_FILE already exists, not overwriting it (use 'make vault-edit')."
    exit 0
fi

umask 077

if [[ ! -f "$PASS_FILE" ]]; then
    openssl rand -base64 32 > "$PASS_FILE"
    echo "Created the vault password file $PASS_FILE. Keep it safe and never commit it."
fi

# Random alphanumeric string of length $1
gen() {
    local s
    s="$(openssl rand -base64 96 | tr -dc 'A-Za-z0-9')"
    printf '%s' "${s:0:$1}"
}

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

cat > "$tmp" <<EOF
---
vault_mariadb_root_password: "$(gen 32)"
vault_mariadb_password: "$(gen 32)"
vault_wp_admin_password: "$(gen 24)"
vault_wp_user_password: "$(gen 24)"
# Only needed when duckdns_enabled is true
vault_duckdns_token: ""
EOF

ansible-vault encrypt --vault-password-file "$PASS_FILE" --output "$VAULT_FILE" "$tmp"
echo "Created the encrypted $VAULT_FILE."
echo "Show it with 'make vault-view', change it with 'make vault-edit'."
