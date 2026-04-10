#!/usr/bin/env bash
set -euo pipefail

: "${OCI_SECURITY_LIST_ID:?OCI_SECURITY_LIST_ID is required}"

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

cat > "$tmpdir/ingress.json" <<'JSON'
[
  {
    "protocol": "6",
    "source": "0.0.0.0/0",
    "sourceType": "CIDR_BLOCK",
    "isStateless": false,
    "tcpOptions": { "destinationPortRange": { "min": 80, "max": 80 } }
  },
  {
    "protocol": "6",
    "source": "0.0.0.0/0",
    "sourceType": "CIDR_BLOCK",
    "isStateless": false,
    "tcpOptions": { "destinationPortRange": { "min": 443, "max": 443 } }
  },
  {
    "protocol": "6",
    "source": "0.0.0.0/0",
    "sourceType": "CIDR_BLOCK",
    "isStateless": false,
    "tcpOptions": { "destinationPortRange": { "min": 3080, "max": 3080 } }
  },
  {
    "protocol": "6",
    "source": "0.0.0.0/0",
    "sourceType": "CIDR_BLOCK",
    "isStateless": false,
    "tcpOptions": { "destinationPortRange": { "min": 3023, "max": 3023 } }
  },
  {
    "protocol": "6",
    "source": "0.0.0.0/0",
    "sourceType": "CIDR_BLOCK",
    "isStateless": false,
    "tcpOptions": { "destinationPortRange": { "min": 3024, "max": 3024 } }
  },
  {
    "protocol": "6",
    "source": "0.0.0.0/0",
    "sourceType": "CIDR_BLOCK",
    "isStateless": false,
    "tcpOptions": { "destinationPortRange": { "min": 3025, "max": 3025 } }
  },
  {
    "protocol": "6",
    "source": "0.0.0.0/0",
    "sourceType": "CIDR_BLOCK",
    "isStateless": false,
    "tcpOptions": { "destinationPortRange": { "min": 22, "max": 22 } }
  }
]
JSON

cat > "$tmpdir/egress.json" <<'JSON'
[
  {
    "protocol": "all",
    "destination": "0.0.0.0/0",
    "destinationType": "CIDR_BLOCK",
    "isStateless": false
  }
]
JSON

oci network security-list update \
  --security-list-id "$OCI_SECURITY_LIST_ID" \
  --ingress-security-rules "file://$tmpdir/ingress.json" \
  --egress-security-rules "file://$tmpdir/egress.json" \
  --force >/dev/null

echo "Updated OCI security list: $OCI_SECURITY_LIST_ID"
