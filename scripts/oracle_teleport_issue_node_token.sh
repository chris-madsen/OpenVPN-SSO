#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${1:-$ROOT_DIR/oracle/iam/.env}"

# shellcheck disable=SC1090
source "$ENV_FILE"

: "${ORACLE_HOST:?ORACLE_HOST is required}"
: "${ORACLE_SSH_USER:?ORACLE_SSH_USER is required}"
: "${ORACLE_SSH_KEY:?ORACLE_SSH_KEY is required}"

ssh -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=no -i "$ORACLE_SSH_KEY" "$ORACLE_SSH_USER@$ORACLE_HOST" '/nix/var/nix/profiles/default/bin/tctl tokens add --type=node --ttl=1h --format=text'
