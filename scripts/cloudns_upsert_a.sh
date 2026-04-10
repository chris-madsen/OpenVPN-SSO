#!/usr/bin/env bash
set -euo pipefail

: "${CLOUDNS_AUTH_ID:?CLOUDNS_AUTH_ID is required}"
: "${CLOUDNS_AUTH_PASSWORD:?CLOUDNS_AUTH_PASSWORD is required}"
: "${CLOUDNS_ZONE:?CLOUDNS_ZONE is required}"
: "${CLOUDNS_HOST:?CLOUDNS_HOST is required}"
: "${CLOUDNS_IPV4:?CLOUDNS_IPV4 is required}"
CLOUDNS_IPV6="${CLOUDNS_IPV6:-}"
CLOUDNS_TTL="${CLOUDNS_TTL:-60}"

api='https://api.cloudns.net'
q() {
  curl -fsS "$1" \
    -G \
    --data-urlencode "auth-id=$CLOUDNS_AUTH_ID" \
    --data-urlencode "auth-password=$CLOUDNS_AUTH_PASSWORD" \
    --data-urlencode "domain-name=$CLOUDNS_ZONE" \
    "${@:2}"
}

assert_success_json() {
  local payload="$1"
  local status
  status="$(printf '%s' "$payload" | jq -r 'try .status // empty' 2>/dev/null || true)"
  if [[ -n "$status" && "$status" != "Success" && "$status" != "success" ]]; then
    echo "ClouDNS API error: $payload" >&2
    return 1
  fi
}

fqdn="$CLOUDNS_ZONE"
if [[ -n "$CLOUDNS_HOST" && "$CLOUDNS_HOST" != "@" ]]; then
  fqdn="$CLOUDNS_HOST.$CLOUDNS_ZONE"
fi

upsert_record() {
  local rtype="$1"
  local rvalue="$2"
  local records_json record_id

  records_json="$(q "$api/dns/records.json")"
  assert_success_json "$records_json"
  record_id="$(printf '%s' "$records_json" | jq -r --arg h "$CLOUDNS_HOST" --arg t "$rtype" '
    to_entries[]
    | select((.value | type) == "object")
    | select(.value.type == $t)
    | select((.value.host // "") == $h)
    | .key
  ' | head -n1)"

  if [[ -n "$record_id" ]]; then
    response="$(q "$api/dns/mod-record.json" \
      --data-urlencode "record-id=$record_id" \
      --data-urlencode "host=$CLOUDNS_HOST" \
      --data-urlencode "record=$rvalue" \
      --data-urlencode "ttl=$CLOUDNS_TTL" \
      --data-urlencode "record-type=$rtype")"
    assert_success_json "$response"
    echo "Updated $rtype $fqdn -> $rvalue"
  else
    response="$(q "$api/dns/add-record.json" \
      --data-urlencode "host=$CLOUDNS_HOST" \
      --data-urlencode "record=$rvalue" \
      --data-urlencode "ttl=$CLOUDNS_TTL" \
      --data-urlencode "record-type=$rtype")"
    assert_success_json "$response"
    echo "Created $rtype $fqdn -> $rvalue"
  fi
}

upsert_record "A" "$CLOUDNS_IPV4"
if [[ -n "$CLOUDNS_IPV6" ]]; then
  upsert_record "AAAA" "$CLOUDNS_IPV6"
fi
