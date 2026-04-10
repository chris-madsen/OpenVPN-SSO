#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATA_DIR="$ROOT_DIR/data"
mkdir -p "$DATA_DIR"

DATA_DIR="$DATA_DIR" python3 - <<'PY'
import ipaddress, urllib.request, pathlib
import os
base = pathlib.Path(os.environ["DATA_DIR"])
v4 = urllib.request.urlopen('https://www.ipdeny.com/ipblocks/data/countries/ee.zone').read().decode().split()
v6 = urllib.request.urlopen('https://www.ipdeny.com/ipv6/ipaddresses/blocks/ee.zone').read().decode().split()
cv4=[str(n) for n in ipaddress.collapse_addresses([ipaddress.ip_network(x) for x in v4])]
cv6=[str(n) for n in ipaddress.collapse_addresses([ipaddress.ip_network(x) for x in v6])]
(base/'ee_ipv4_cidrs.txt').write_text('\n'.join(cv4)+'\n')
(base/'ee_ipv6_cidrs.txt').write_text('\n'.join(cv6)+'\n')
print(f'Updated {len(cv4)} IPv4 and {len(cv6)} IPv6 CIDRs in {base}')
PY
