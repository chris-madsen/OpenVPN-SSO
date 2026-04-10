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
: "${AUTH_DOMAIN:?AUTH_DOMAIN is required}"
: "${TELEPORT_DOMAIN:?TELEPORT_DOMAIN is required}"
: "${AUTHENTIK_BOOTSTRAP_EMAIL:?AUTHENTIK_BOOTSTRAP_EMAIL is required}"
: "${TELEPORT_CLUSTER_NAME:?TELEPORT_CLUSTER_NAME is required}"
: "${TELEPORT_WEB_LISTEN:?TELEPORT_WEB_LISTEN is required}"
: "${TELEPORT_PROXY_SSH_LISTEN:=0.0.0.0:3023}"
: "${TELEPORT_TUNNEL_LISTEN:?TELEPORT_TUNNEL_LISTEN is required}"
: "${TELEPORT_PUBLIC_ADDR:?TELEPORT_PUBLIC_ADDR is required}"
: "${TELEPORT_TUNNEL_PUBLIC_ADDR:?TELEPORT_TUNNEL_PUBLIC_ADDR is required}"
: "${TELEPORT_SSH_PUBLIC_ADDR:?TELEPORT_SSH_PUBLIC_ADDR is required}"
: "${TELEPORT_SSH_LISTEN:?TELEPORT_SSH_LISTEN is required}"

AUTHENTIK_IMAGE="${AUTHENTIK_IMAGE:-ghcr.io/goauthentik/server:2025.8}"
AUTHENTIK_POSTGRES_IMAGE="${AUTHENTIK_POSTGRES_IMAGE:-docker.io/library/postgres:16-alpine}"
AUTHENTIK_REDIS_IMAGE="${AUTHENTIK_REDIS_IMAGE:-docker.io/library/redis:7-alpine}"
IAM_SLICE_CPU_QUOTA="${IAM_SLICE_CPU_QUOTA:-350%}"
IAM_SLICE_MEMORY_MAX="${IAM_SLICE_MEMORY_MAX:-10G}"
IAM_SLICE_TASKS_MAX="${IAM_SLICE_TASKS_MAX:-4096}"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no -i "$ORACLE_SSH_KEY" "$ORACLE_SSH_USER@$ORACLE_HOST")
SCP=(scp -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no -i "$ORACLE_SSH_KEY")

BASE_CONFIG_PATH="${ORACLE_BASE_CONFIG_PATH:-}"
if [[ -z "$BASE_CONFIG_PATH" ]]; then
  BASE_CONFIG_PATH="$(${SSH[@]} 'find /nix/store -maxdepth 1 -type d -name "*-source" | while read -r d; do [ -f "$d/configuration.nix" ] && grep -q "services.openiscsi" "$d/configuration.nix" && echo "$d/configuration.nix" && break; done')"
fi

if [[ -z "$BASE_CONFIG_PATH" ]]; then
  echo "Unable to auto-detect Oracle base configuration path. Set ORACLE_BASE_CONFIG_PATH in oracle/iam/.env"
  exit 1
fi

echo "Using base config: $BASE_CONFIG_PATH"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

sed \
  -e "s|__BASE_CONFIG_PATH__|$BASE_CONFIG_PATH|g" \
  "$ROOT_DIR/oracle/iam/nixos/flake.nix.tmpl" > "$workdir/flake.nix"

sed \
  -e "s|__AUTH_DOMAIN__|$AUTH_DOMAIN|g" \
  -e "s|__TELEPORT_DOMAIN__|$TELEPORT_DOMAIN|g" \
  -e "s|__AUTHENTIK_IMAGE__|$AUTHENTIK_IMAGE|g" \
  -e "s|__AUTHENTIK_POSTGRES_IMAGE__|$AUTHENTIK_POSTGRES_IMAGE|g" \
  -e "s|__AUTHENTIK_REDIS_IMAGE__|$AUTHENTIK_REDIS_IMAGE|g" \
  -e "s|__AUTHENTIK_BOOTSTRAP_EMAIL__|$AUTHENTIK_BOOTSTRAP_EMAIL|g" \
  -e "s|__TELEPORT_CLUSTER_NAME__|$TELEPORT_CLUSTER_NAME|g" \
  -e "s|__TELEPORT_WEB_LISTEN__|$TELEPORT_WEB_LISTEN|g" \
  -e "s|__TELEPORT_PROXY_SSH_LISTEN__|$TELEPORT_PROXY_SSH_LISTEN|g" \
  -e "s|__TELEPORT_TUNNEL_LISTEN__|$TELEPORT_TUNNEL_LISTEN|g" \
  -e "s|__TELEPORT_PUBLIC_ADDR__|$TELEPORT_PUBLIC_ADDR|g" \
  -e "s|__TELEPORT_TUNNEL_PUBLIC_ADDR__|$TELEPORT_TUNNEL_PUBLIC_ADDR|g" \
  -e "s|__TELEPORT_SSH_PUBLIC_ADDR__|$TELEPORT_SSH_PUBLIC_ADDR|g" \
  -e "s|__TELEPORT_SSH_LISTEN__|$TELEPORT_SSH_LISTEN|g" \
  -e "s|__IAM_SLICE_CPU_QUOTA__|$IAM_SLICE_CPU_QUOTA|g" \
  -e "s|__IAM_SLICE_MEMORY_MAX__|$IAM_SLICE_MEMORY_MAX|g" \
  -e "s|__IAM_SLICE_TASKS_MAX__|$IAM_SLICE_TASKS_MAX|g" \
  "$ROOT_DIR/oracle/iam/nixos/oracle-iam.nix.tmpl" > "$workdir/oracle-iam.nix"

"${SSH[@]}" 'mkdir -p /root/openvpn-iac/oracle/nixos-iam'
"${SCP[@]}" "$workdir/flake.nix" "$workdir/oracle-iam.nix" "$ORACLE_SSH_USER@$ORACLE_HOST:/root/openvpn-iac/oracle/nixos-iam/"

"${SSH[@]}" 'NIXPKGS_ALLOW_INSECURE=1 nixos-rebuild switch --flake /root/openvpn-iac/oracle/nixos-iam#oracle-iam --impure'

"${SSH[@]}" 'systemctl --no-pager --full status authentik-secrets.service authentik-network.service authentik-postgres.service authentik-redis.service authentik-server.service authentik-worker.service caddy.service teleport.service'

printf "Oracle IAM NixOS apply done.\n"
printf "  Authentik URL: https://%s\n" "$AUTH_DOMAIN"
printf "  Teleport URL:  https://%s\n" "$TELEPORT_PUBLIC_ADDR"
