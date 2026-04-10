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

: "${AWS_HOST:?AWS_HOST is required}"
: "${AWS_SSH_USER:?AWS_SSH_USER is required}"
: "${AWS_SSH_KEY:?AWS_SSH_KEY is required}"
: "${TELEPORT_NODE_TOKEN:?TELEPORT_NODE_TOKEN is required}"

AWS_NODE_NAME="${AWS_NODE_NAME:-aws-openvpn}"
TELEPORT_NIX_STORE_PATH="${TELEPORT_NIX_STORE_PATH:-/nix/store/qk1k8f36s1w2i7klaqsfw17lmln7zv4q-teleport-17.4.8}"
TELEPORT_CA_PIN="${TELEPORT_CA_PIN:-}"
TELEPORT_AUTH_ADDR="${TELEPORT_AUTH_ADDR:-}"
TELEPORT_PROXY_ADDR="${TELEPORT_PROXY_ADDR:-}"

TELEPORT_CA_PIN_YAML=""
if [[ -n "$TELEPORT_CA_PIN" ]]; then
  TELEPORT_CA_PIN_YAML="  ca_pin: $TELEPORT_CA_PIN"
fi

if [[ -n "$TELEPORT_AUTH_ADDR" ]]; then
  TELEPORT_JOIN_ENDPOINT_YAML="  auth_server: $TELEPORT_AUTH_ADDR"
elif [[ -n "$TELEPORT_PROXY_ADDR" ]]; then
  TELEPORT_JOIN_ENDPOINT_YAML="  proxy_server: $TELEPORT_PROXY_ADDR"
else
  echo "Either TELEPORT_AUTH_ADDR or TELEPORT_PROXY_ADDR must be set in $ENV_FILE"
  exit 1
fi

ssh -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no -i "$AWS_SSH_KEY" "$AWS_SSH_USER@$AWS_HOST" 'bash -s' <<REMOTE
set -euo pipefail

if ! command -v nix >/dev/null 2>&1; then
  curl -fsSL https://nixos.org/nix/install | sh -s -- --daemon --yes
fi
if [ -f /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi

if ! [ -x "${TELEPORT_NIX_STORE_PATH}/bin/teleport" ]; then
  nix-store --realise "${TELEPORT_NIX_STORE_PATH}"
fi

sudo mkdir -p /etc/teleport /var/lib/teleport
sudo tee /etc/teleport/node.yaml >/dev/null <<YAML
version: v3
teleport:
  nodename: ${AWS_NODE_NAME}
  data_dir: /var/lib/teleport
${TELEPORT_CA_PIN_YAML}
  join_params:
    method: token
    token_name: ${TELEPORT_NODE_TOKEN}
${TELEPORT_JOIN_ENDPOINT_YAML}
  log:
    output: stderr
    severity: INFO
auth_service:
  enabled: false
proxy_service:
  enabled: false
ssh_service:
  enabled: true
  labels:
    role: aws-openvpn
YAML

sudo tee /etc/systemd/system/teleport-node.service >/dev/null <<'UNIT'
[Unit]
Description=Teleport Node Service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=${TELEPORT_NIX_STORE_PATH}/bin/teleport start --config=/etc/teleport/node.yaml
Restart=always
RestartSec=5
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
UNIT

sudo systemctl daemon-reload
sudo systemctl enable teleport-node.service
sudo systemctl restart teleport-node.service
sudo systemctl --no-pager --full status teleport-node.service | sed -n '1,120p'
REMOTE

echo "AWS Teleport node deployed: $AWS_HOST"
