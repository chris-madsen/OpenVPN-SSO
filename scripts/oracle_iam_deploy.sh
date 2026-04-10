#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${1:-$ROOT_DIR/oracle/iam/.env}"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Env file not found: $ENV_FILE"
  echo "Copy oracle/iam/.env.example -> oracle/iam/.env and fill values"
  exit 1
fi

# shellcheck disable=SC1090
source "$ENV_FILE"

: "${ORACLE_HOST:?ORACLE_HOST is required}"
: "${ORACLE_SSH_USER:?ORACLE_SSH_USER is required}"
: "${ORACLE_SSH_KEY:?ORACLE_SSH_KEY is required}"
: "${AUTH_DOMAIN:?AUTH_DOMAIN is required}"
: "${TELEPORT_DOMAIN:?TELEPORT_DOMAIN is required}"

AUTHENTIK_IMAGE="${AUTHENTIK_IMAGE:-ghcr.io/goauthentik/server:2025.8}"
AUTHENTIK_POSTGRES_IMAGE="${AUTHENTIK_POSTGRES_IMAGE:-docker.io/library/postgres:16-alpine}"
AUTHENTIK_REDIS_IMAGE="${AUTHENTIK_REDIS_IMAGE:-docker.io/library/redis:7-alpine}"
AUTHENTIK_POSTGRES_DB="${AUTHENTIK_POSTGRES_DB:-authentik}"
AUTHENTIK_POSTGRES_USER="${AUTHENTIK_POSTGRES_USER:-authentik}"
TELEPORT_NIX_PACKAGE="${TELEPORT_NIX_PACKAGE:-teleport_17}"
TELEPORT_CLUSTER_NAME="${TELEPORT_CLUSTER_NAME:-$TELEPORT_DOMAIN}"
TELEPORT_WEB_LISTEN="${TELEPORT_WEB_LISTEN:-0.0.0.0:3080}"
TELEPORT_TUNNEL_LISTEN="${TELEPORT_TUNNEL_LISTEN:-0.0.0.0:3024}"
TELEPORT_SSH_LISTEN="${TELEPORT_SSH_LISTEN:-0.0.0.0:3022}"
TELEPORT_PUBLIC_ADDR="${TELEPORT_PUBLIC_ADDR:-$TELEPORT_DOMAIN:3080}"
TELEPORT_TUNNEL_PUBLIC_ADDR="${TELEPORT_TUNNEL_PUBLIC_ADDR:-$TELEPORT_DOMAIN:3024}"
TELEPORT_SSH_PUBLIC_ADDR="${TELEPORT_SSH_PUBLIC_ADDR:-$TELEPORT_DOMAIN:3023}"
IAM_SLICE_CPU_QUOTA="${IAM_SLICE_CPU_QUOTA:-350%}"
IAM_SLICE_MEMORY_MAX="${IAM_SLICE_MEMORY_MAX:-10G}"
IAM_SLICE_TASKS_MAX="${IAM_SLICE_TASKS_MAX:-4096}"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no -i "$ORACLE_SSH_KEY" "$ORACLE_SSH_USER@$ORACLE_HOST")
SCP=(scp -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no -i "$ORACLE_SSH_KEY")

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

# Render unit files
sed \
  -e "s|__IAM_SLICE_CPU_QUOTA__|$IAM_SLICE_CPU_QUOTA|g" \
  -e "s|__IAM_SLICE_MEMORY_MAX__|$IAM_SLICE_MEMORY_MAX|g" \
  -e "s|__IAM_SLICE_TASKS_MAX__|$IAM_SLICE_TASKS_MAX|g" \
  "$ROOT_DIR/oracle/iam/systemd/iam.slice" > "$workdir/iam.slice"

for unit in authentik-postgres.service authentik-redis.service authentik-server.service authentik-worker.service; do
  sed \
    -e "s|__AUTHENTIK_IMAGE__|$AUTHENTIK_IMAGE|g" \
    -e "s|__AUTHENTIK_POSTGRES_IMAGE__|$AUTHENTIK_POSTGRES_IMAGE|g" \
    -e "s|__AUTHENTIK_REDIS_IMAGE__|$AUTHENTIK_REDIS_IMAGE|g" \
    "$ROOT_DIR/oracle/iam/systemd/$unit" > "$workdir/$unit"
done

cp "$ROOT_DIR/oracle/iam/systemd/authentik-network.service" "$workdir/"
cp "$ROOT_DIR/oracle/iam/systemd/caddy-authentik.service" "$workdir/"
cp "$ROOT_DIR/oracle/iam/systemd/teleport.service" "$workdir/"

sed \
  -e "s|\${AUTH_DOMAIN}|$AUTH_DOMAIN|g" \
  "$ROOT_DIR/oracle/iam/templates/Caddyfile.tmpl" > "$workdir/Caddyfile"

sed \
  -e "s|\${TELEPORT_CLUSTER_NAME}|$TELEPORT_CLUSTER_NAME|g" \
  -e "s|\${TELEPORT_WEB_LISTEN}|$TELEPORT_WEB_LISTEN|g" \
  -e "s|\${TELEPORT_TUNNEL_LISTEN}|$TELEPORT_TUNNEL_LISTEN|g" \
  -e "s|\${TELEPORT_PUBLIC_ADDR}|$TELEPORT_PUBLIC_ADDR|g" \
  -e "s|\${TELEPORT_TUNNEL_PUBLIC_ADDR}|$TELEPORT_TUNNEL_PUBLIC_ADDR|g" \
  -e "s|\${TELEPORT_SSH_PUBLIC_ADDR}|$TELEPORT_SSH_PUBLIC_ADDR|g" \
  -e "s|\${TELEPORT_SSH_LISTEN}|$TELEPORT_SSH_LISTEN|g" \
  "$ROOT_DIR/oracle/iam/templates/teleport.yaml.tmpl" > "$workdir/teleport.yaml"

cat > "$workdir/authentik.env" <<ENV
AUTHENTIK_POSTGRES_DB=$AUTHENTIK_POSTGRES_DB
AUTHENTIK_POSTGRES_USER=$AUTHENTIK_POSTGRES_USER
AUTHENTIK_POSTGRES_PASSWORD=${AUTHENTIK_POSTGRES_PASSWORD:-}
AUTHENTIK_SECRET_KEY=${AUTHENTIK_SECRET_KEY:-}
AUTHENTIK_BOOTSTRAP_EMAIL=${AUTHENTIK_BOOTSTRAP_EMAIL:-admin@$AUTH_DOMAIN}
AUTHENTIK_BOOTSTRAP_PASSWORD=${AUTHENTIK_BOOTSTRAP_PASSWORD:-}
ENV

"${SSH[@]}" 'mkdir -p /root/openvpn-iac/oracle/iam /etc/authentik /etc/caddy /etc/systemd/system /var/lib/authentik/{postgres,redis,media,certs,custom-templates} /var/lib/teleport'
"${SCP[@]}" "$workdir"/* "$ORACLE_SSH_USER@$ORACLE_HOST:/root/openvpn-iac/oracle/iam/"

"${SSH[@]}" "TELEPORT_NIX_PACKAGE=$TELEPORT_NIX_PACKAGE bash -s" <<'REMOTE'
set -euo pipefail

if ! command -v nix >/dev/null 2>&1; then
  echo "nix is required on Oracle host" >&2
  exit 1
fi

NIXPKGS_ALLOW_INSECURE=1 nix profile install --impure --extra-experimental-features "nix-command flakes" \
  nixpkgs#podman \
  nixpkgs#openssl \
  nixpkgs#jq \
  nixpkgs#caddy \
  "nixpkgs#${TELEPORT_NIX_PACKAGE}"

install -m 600 /root/openvpn-iac/oracle/iam/authentik.env /etc/authentik/authentik.env

# Generate secrets if absent.
if ! grep -q '^AUTHENTIK_POSTGRES_PASSWORD=.' /etc/authentik/authentik.env; then
  pw="$(openssl rand -hex 24)"
  sed -i "s|^AUTHENTIK_POSTGRES_PASSWORD=.*|AUTHENTIK_POSTGRES_PASSWORD=${pw}|" /etc/authentik/authentik.env
fi
if ! grep -q '^AUTHENTIK_SECRET_KEY=.' /etc/authentik/authentik.env; then
  sk="$(openssl rand -hex 32)"
  sed -i "s|^AUTHENTIK_SECRET_KEY=.*|AUTHENTIK_SECRET_KEY=${sk}|" /etc/authentik/authentik.env
fi
if ! grep -q '^AUTHENTIK_BOOTSTRAP_PASSWORD=.' /etc/authentik/authentik.env; then
  bp="$(openssl rand -hex 16)"
  sed -i "s|^AUTHENTIK_BOOTSTRAP_PASSWORD=.*|AUTHENTIK_BOOTSTRAP_PASSWORD=${bp}|" /etc/authentik/authentik.env
fi

install -m 644 /root/openvpn-iac/oracle/iam/Caddyfile /etc/caddy/Caddyfile
install -m 644 /root/openvpn-iac/oracle/iam/teleport.yaml /etc/teleport.yaml

for f in iam.slice authentik-network.service authentik-postgres.service authentik-redis.service authentik-server.service authentik-worker.service caddy-authentik.service teleport.service; do
  install -m 644 "/root/openvpn-iac/oracle/iam/$f" "/etc/systemd/system/$f"
done

systemctl daemon-reload
systemctl start iam.slice || true
systemctl enable --now authentik-network.service
systemctl enable --now authentik-postgres.service
systemctl enable --now authentik-redis.service
systemctl enable --now authentik-server.service
systemctl enable --now authentik-worker.service
systemctl enable --now caddy-authentik.service
systemctl enable --now teleport.service

systemctl --no-pager --full status authentik-server.service authentik-worker.service caddy-authentik.service teleport.service
REMOTE

echo "Oracle IAM deploy finished:"
echo "  Authentik URL: https://$AUTH_DOMAIN"
echo "  Teleport URL:  https://$TELEPORT_PUBLIC_ADDR"
echo "Bootstrap creds are in /etc/authentik/authentik.env on Oracle host."
