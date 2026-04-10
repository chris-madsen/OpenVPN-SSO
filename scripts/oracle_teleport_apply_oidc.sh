#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${1:-$ROOT_DIR/oracle/iam/.env}"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Env file not found: $ENV_FILE"
  exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

: "${ORACLE_HOST:?ORACLE_HOST is required}"
: "${ORACLE_SSH_USER:?ORACLE_SSH_USER is required}"
: "${ORACLE_SSH_KEY:?ORACLE_SSH_KEY is required}"
: "${OIDC_ISSUER_URL:?OIDC_ISSUER_URL is required}"
: "${OIDC_CLIENT_ID:?OIDC_CLIENT_ID is required}"
: "${OIDC_CLIENT_SECRET:?OIDC_CLIENT_SECRET is required}"

TELEPORT_PUBLIC_HOSTPORT="${TELEPORT_PUBLIC_ADDR:-$TELEPORT_DOMAIN:3080}"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

sed \
  -e "s|\${OIDC_ISSUER_URL}|$OIDC_ISSUER_URL|g" \
  -e "s|\${OIDC_CLIENT_ID}|$OIDC_CLIENT_ID|g" \
  -e "s|\${OIDC_CLIENT_SECRET}|$OIDC_CLIENT_SECRET|g" \
  -e "s|\${TELEPORT_PUBLIC_HOSTPORT}|$TELEPORT_PUBLIC_HOSTPORT|g" \
  "$ROOT_DIR/oracle/iam/templates/teleport-oidc.yaml.tmpl" > "$workdir/teleport-oidc.yaml"

scp -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no -i "$ORACLE_SSH_KEY" "$workdir/teleport-oidc.yaml" "$ORACLE_SSH_USER@$ORACLE_HOST:/root/openvpn-iac/oracle/iam/teleport-oidc.yaml"

ssh -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no -i "$ORACLE_SSH_KEY" "$ORACLE_SSH_USER@$ORACLE_HOST" 'bash -s' <<'REMOTE'
set -euo pipefail
/nix/var/nix/profiles/default/bin/tctl create -f /root/openvpn-iac/oracle/iam/teleport-oidc.yaml
cat > /root/openvpn-iac/oracle/iam/cluster-auth-preference.yaml <<'YAML'
kind: cluster_auth_preference
metadata:
  name: cluster-auth-preference
spec:
  type: oidc
  connector_name: authentik
  second_factor: otp
  allow_local_auth: true
version: v2
YAML
/nix/var/nix/profiles/default/bin/tctl create -f /root/openvpn-iac/oracle/iam/cluster-auth-preference.yaml
REMOTE

echo "Teleport OIDC connector applied."
