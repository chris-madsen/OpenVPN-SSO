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

: "${AUTH_DOMAIN:?AUTH_DOMAIN is required}"
: "${TELEPORT_DOMAIN:?TELEPORT_DOMAIN is required}"

AUTHENTIK_NAMESPACE="${AUTHENTIK_NAMESPACE:-iam-system}"
: "${AUTHENTIK_ALLOWED_EMAILS:?AUTHENTIK_ALLOWED_EMAILS is required (comma-separated emails)}"
AUTHENTIK_GOOGLE_CLIENT_ID="${AUTHENTIK_GOOGLE_CLIENT_ID:-}"
AUTHENTIK_GOOGLE_CLIENT_SECRET="${AUTHENTIK_GOOGLE_CLIENT_SECRET:-}"
AUTHENTIK_GOOGLE_OAUTH_CLIENT="${AUTHENTIK_GOOGLE_OAUTH_CLIENT:-authentik-google-broker}"
AUTHENTIK_GOOGLE_SOURCE_SLUG="${AUTHENTIK_GOOGLE_SOURCE_SLUG:-google}"

DEFAULT_KUBECONFIG="/home/ilja/oracle/free/OKE/kubeconfig.public"
AUTHENTIK_KUBECONFIG="${AUTHENTIK_KUBECONFIG:-${KUBECONFIG_PATH:-$DEFAULT_KUBECONFIG}}"

OPENVPN_PUBLIC_HOST="${OPENVPN_PUBLIC_HOST:-}"
if [[ -z "$OPENVPN_PUBLIC_HOST" ]]; then
  if output="$(cd "$ROOT_DIR" && tofu output -raw access_server_client_url 2>/dev/null || true)"; then
    OPENVPN_PUBLIC_HOST="$(printf '%s\n' "$output" | sed -E 's#^https?://([^/:]+).*$#\1#')"
  fi
fi
if [[ -z "$OPENVPN_PUBLIC_HOST" ]]; then
  OPENVPN_PUBLIC_HOST="aws-openvpn-server.abrdns.com"
fi

OPENVPN_SAML_ENTITY_ID="${OPENVPN_SAML_ENTITY_ID:-https://${OPENVPN_PUBLIC_HOST}/saml/metadata}"
OPENVPN_SAML_ACS_URL="${OPENVPN_SAML_ACS_URL:-https://${OPENVPN_PUBLIC_HOST}/saml/acs}"
# IdP entity ID should identify Authentik provider metadata, not the OpenVPN SP.
OPENVPN_SAML_IDP_ISSUER="${OPENVPN_SAML_IDP_ISSUER:-https://${AUTH_DOMAIN}/application/saml/openvpn-as/metadata/}"
TELEPORT_OIDC_REDIRECT_URL="${TELEPORT_OIDC_REDIRECT_URL:-https://${TELEPORT_DOMAIN}/v1/webapi/oidc/callback}"

upsert_env() {
  local key="$1"
  local value="$2"
  local escaped
  escaped="$(printf '%q' "$value")"
  if grep -q "^${key}=" "$ENV_FILE"; then
    sed -i "s|^${key}=.*|${key}=${escaped}|" "$ENV_FILE"
  else
    printf '%s=%s\n' "$key" "$escaped" >> "$ENV_FILE"
  fi
}

resolve_oracle_host() {
  local resolver="/home/ilja/oracle/free/OKE/scripts/resolve-worker-host.sh"
  if [[ -x "$resolver" ]]; then
    "$resolver" 2>/dev/null || true
  fi
}

maybe_load_google_oauth_from_gcloud() {
  local is_web_client_id='^[0-9]+-[A-Za-z0-9_-]+\.apps\.googleusercontent\.com$'

  if [[ -n "$AUTHENTIK_GOOGLE_CLIENT_ID" || -n "$AUTHENTIK_GOOGLE_CLIENT_SECRET" ]]; then
    if [[ -z "$AUTHENTIK_GOOGLE_CLIENT_ID" || -z "$AUTHENTIK_GOOGLE_CLIENT_SECRET" ]]; then
      echo "AUTHENTIK_GOOGLE_CLIENT_ID and AUTHENTIK_GOOGLE_CLIENT_SECRET must be set together."
      return 1
    fi
    if [[ ! "$AUTHENTIK_GOOGLE_CLIENT_ID" =~ $is_web_client_id ]]; then
      cat >&2 <<EOF
Invalid AUTHENTIK_GOOGLE_CLIENT_ID format: $AUTHENTIK_GOOGLE_CLIENT_ID
Expected a Google Web OAuth client id ending with .apps.googleusercontent.com
Do not use gcloud iam oauth-clients UUID ids here (those are workforce OAuth clients and break Google Sign-In).
EOF
      return 1
    fi
    return 0
  fi

  # Keep backward compatibility with existing env var names only.
  # Intentionally do not auto-load from `gcloud iam oauth-clients`:
  # those clients are for workforce OAuth and their UUID client ids are
  # rejected by accounts.google.com for Authentik Google source flows.
  echo "Google OAuth credentials are not set. Provide AUTHENTIK_GOOGLE_CLIENT_ID (.apps.googleusercontent.com) and AUTHENTIK_GOOGLE_CLIENT_SECRET in $ENV_FILE."
  return 1
}

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl is required for Kubernetes-native Authentik bootstrap"
  exit 1
fi
if [[ ! -f "$AUTHENTIK_KUBECONFIG" ]]; then
  echo "Kubeconfig not found: $AUTHENTIK_KUBECONFIG"
  exit 1
fi

KUBECTL=(kubectl --kubeconfig "$AUTHENTIK_KUBECONFIG")
if ! "${KUBECTL[@]}" -n "$AUTHENTIK_NAMESPACE" get deploy authentik-server >/dev/null 2>&1; then
  echo "authentik-server deployment not found in namespace $AUTHENTIK_NAMESPACE"
  exit 1
fi

maybe_load_google_oauth_from_gcloud

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

cat >"$workdir/authentik-bootstrap.py" <<'PY'
import json
import os

from authentik.core.models import Application
from authentik.crypto.models import CertificateKeyPair
from authentik.flows.models import Flow, FlowStageBinding
from authentik.policies.expression.models import ExpressionPolicy
from authentik.providers.oauth2.models import OAuth2Provider, ScopeMapping
from authentik.providers.saml.models import SAMLProvider, SAMLPropertyMapping
from authentik.stages.identification.models import IdentificationStage
from authentik.sources.oauth.models import OAuthSource
from authentik.sources.oauth.types.registry import registry
from django.contrib.auth import get_user_model


def flow(slug: str) -> Flow:
    return Flow.objects.get(slug=slug)


def scope(scope_name: str) -> ScopeMapping:
    return ScopeMapping.objects.get(scope_name=scope_name)


def saml_mapping(name: str) -> SAMLPropertyMapping:
    return SAMLPropertyMapping.objects.get(name=name)


def select_signing_kp() -> CertificateKeyPair | None:
    preferred = [
        "authentik Self-signed Certificate",
        "authentik Internal JWT Certificate",
    ]
    for name in preferred:
        kp = CertificateKeyPair.objects.filter(name=name).first()
        if kp is not None:
            return kp
    return CertificateKeyPair.objects.order_by("name").first()


def ensure_local_users_for_allowed_emails(emails: list[str]) -> None:
    User = get_user_model()
    for email in emails:
        # Look up by email first, then by username==email. This avoids accidental
        # enrollment prompts if an operator previously created a local user with
        # username=email but left email blank.
        existing = User.objects.filter(email__iexact=email).first() or User.objects.filter(username=email).first()
        if existing is not None:
            changed = False
            if not existing.email:
                existing.email = email
                changed = True
            if not existing.username:
                existing.username = email
                changed = True
            if not existing.is_active:
                existing.is_active = True
                changed = True
            if changed:
                existing.save(update_fields=["username", "email", "is_active"])
            continue

        username = email
        name = email.split("@", 1)[0]
        user = User(username=username, email=email, name=name, is_active=True)
        user.set_unusable_password()
        user.save()


def configure_openvpn_google_only_flow(google_source: OAuthSource, default_authn_flow: Flow) -> Flow:
    ident_stage, _ = IdentificationStage.objects.get_or_create(
        name="openvpn-google-only-identification",
        defaults={
            "user_fields": [],
            "show_source_labels": True,
            "show_matched_user": False,
            "pretend_user_exists": True,
            "enable_remember_me": False,
        },
    )
    ident_stage.user_fields = []
    ident_stage.show_source_labels = True
    ident_stage.show_matched_user = False
    ident_stage.pretend_user_exists = True
    ident_stage.enable_remember_me = False
    ident_stage.save()
    ident_stage.sources.set([google_source])

    login_binding = FlowStageBinding.objects.filter(target=default_authn_flow, order=100).first()
    if login_binding is None:
        raise RuntimeError("Unable to locate default login stage binding in default-authentication-flow (order=100)")
    login_stage = login_binding.stage

    openvpn_authn_flow, _ = Flow.objects.get_or_create(
        slug="openvpn-google-only-authentication",
        defaults={
            "name": "OpenVPN Google-only Login",
            "title": "Sign in with Google",
            "designation": "authentication",
        },
    )
    openvpn_authn_flow.name = "OpenVPN Google-only Login"
    openvpn_authn_flow.title = "Sign in with Google"
    openvpn_authn_flow.designation = "authentication"
    openvpn_authn_flow.save()

    FlowStageBinding.objects.update_or_create(
        target=openvpn_authn_flow,
        order=10,
        defaults={"stage": ident_stage},
    )
    FlowStageBinding.objects.update_or_create(
        target=openvpn_authn_flow,
        order=100,
        defaults={"stage": login_stage},
    )
    FlowStageBinding.objects.filter(target=openvpn_authn_flow).exclude(order__in=[10, 100]).delete()
    FlowStageBinding.objects.filter(target=openvpn_authn_flow, order=10).exclude(stage=ident_stage).delete()
    FlowStageBinding.objects.filter(target=openvpn_authn_flow, order=100).exclude(stage=login_stage).delete()

    return openvpn_authn_flow


auth_domain = os.environ["AUTH_DOMAIN"].strip()
teleport_domain = os.environ["TELEPORT_DOMAIN"].strip()
allowed_emails = sorted({
    x.strip().lower()
    for x in os.environ.get("AUTHENTIK_ALLOWED_EMAILS", "").split(",")
    if x.strip()
})
openvpn_saml_entity_id = os.environ["OPENVPN_SAML_ENTITY_ID"].strip()
openvpn_saml_acs_url = os.environ["OPENVPN_SAML_ACS_URL"].strip()
openvpn_saml_idp_issuer = os.environ["OPENVPN_SAML_IDP_ISSUER"].strip()
teleport_oidc_redirect_url = os.environ["TELEPORT_OIDC_REDIRECT_URL"].strip()
google_client_id = os.environ.get("AUTHENTIK_GOOGLE_CLIENT_ID", "").strip()
google_client_secret = os.environ.get("AUTHENTIK_GOOGLE_CLIENT_SECRET", "").strip()
google_source_slug = os.environ.get("AUTHENTIK_GOOGLE_SOURCE_SLUG", "google").strip() or "google"


default_authn_flow = flow("default-authentication-flow")
default_provider_authz = flow("default-provider-authorization-implicit-consent")
default_provider_invalidation = flow("default-provider-invalidation-flow")
default_source_authn = flow("default-source-authentication")
default_source_enrollment = flow("default-source-enrollment")

# Teleport OIDC provider + application
teleport_provider, _ = OAuth2Provider.objects.get_or_create(
    name="teleport-oidc",
    defaults={
        "authentication_flow": default_authn_flow,
        "authorization_flow": default_provider_authz,
        "invalidation_flow": default_provider_invalidation,
        "client_type": "confidential",
        "_redirect_uris": [{"matching_mode": "strict", "url": teleport_oidc_redirect_url}],
    },
)
teleport_provider.authentication_flow = default_authn_flow
teleport_provider.authorization_flow = default_provider_authz
teleport_provider.invalidation_flow = default_provider_invalidation
teleport_provider.client_type = "confidential"
teleport_provider._redirect_uris = [{"matching_mode": "strict", "url": teleport_oidc_redirect_url}]
teleport_provider.save()
teleport_provider.property_mappings.set([scope("openid"), scope("email"), scope("profile")])

teleport_app, _ = Application.objects.get_or_create(
    slug="teleport",
    defaults={
        "name": "Teleport",
        "provider": teleport_provider,
    },
)
if teleport_app.provider_id != teleport_provider.pk:
    teleport_app.provider = teleport_provider
    teleport_app.save(update_fields=["provider"])

# OpenVPN SAML provider + application
email_mapping = saml_mapping("authentik default SAML Mapping: Email")
username_mapping = saml_mapping("authentik default SAML Mapping: Username")

openvpn_provider, _ = SAMLProvider.objects.get_or_create(
    name="openvpn-as-saml",
    defaults={
        "authentication_flow": default_authn_flow,
        "authorization_flow": default_provider_authz,
        "invalidation_flow": default_provider_invalidation,
        "acs_url": openvpn_saml_acs_url,
        "sp_binding": "post",
        "audience": openvpn_saml_entity_id,
        "issuer": openvpn_saml_idp_issuer,
        "name_id_mapping": email_mapping,
        "sign_assertion": True,
        "sign_response": True,
    },
)
openvpn_provider.authentication_flow = default_authn_flow
openvpn_provider.authorization_flow = default_provider_authz
openvpn_provider.invalidation_flow = default_provider_invalidation
openvpn_provider.acs_url = openvpn_saml_acs_url
openvpn_provider.sp_binding = "post"
openvpn_provider.audience = openvpn_saml_entity_id
openvpn_provider.issuer = openvpn_saml_idp_issuer
openvpn_provider.name_id_mapping = email_mapping
openvpn_provider.sign_assertion = True
openvpn_provider.sign_response = True
signing_kp = select_signing_kp()
if signing_kp is not None:
    openvpn_provider.signing_kp = signing_kp
openvpn_provider.save()
openvpn_provider.property_mappings.set([email_mapping, username_mapping])

openvpn_app, _ = Application.objects.get_or_create(
    slug="openvpn-as",
    defaults={
        "name": "OpenVPN Access Server",
        "provider": openvpn_provider,
    },
)
if openvpn_app.provider_id != openvpn_provider.pk:
    openvpn_app.provider = openvpn_provider
    openvpn_app.save(update_fields=["provider"])

# Restrict OpenVPN app access to explicit email allowlist
policy_name = "allow-openvpn-email-list"
if allowed_emails:
    # Keep allowlisted identities pre-provisioned to skip source enrollment
    # username prompts during first Google login.
    ensure_local_users_for_allowed_emails(allowed_emails)
    expression = f"return bool(request.user and getattr(request.user, 'email', None) and request.user.email.lower() in {allowed_emails!r})"
    allow_policy, _ = ExpressionPolicy.objects.get_or_create(
        name=policy_name,
        defaults={
            "expression": expression,
        },
    )
    allow_policy.expression = expression
    allow_policy.save()
    binding, _ = openvpn_app.bindings.update_or_create(
        policy=allow_policy,
        defaults={
            "enabled": True,
            "negate": False,
            "failure_result": False,
            "timeout": 30,
            "order": 0,
        },
    )
    openvpn_app.bindings.exclude(pk=binding.pk).delete()
else:
    openvpn_app.bindings.all().delete()

# Google source
google_source_enabled = False
openvpn_google_only_flow_enabled = False
openvpn_authentication_flow_slug = default_authn_flow.slug
google_redirect_uri = f"https://{auth_domain}/source/oauth/callback/{google_source_slug}/"
if google_client_id and google_client_secret:
    google_source, _ = OAuthSource.objects.get_or_create(
        slug=google_source_slug,
        defaults={
            "name": "Google Cloud Identity",
            "provider_type": "google",
            "authentication_flow": default_source_authn,
            "enrollment_flow": default_source_enrollment,
            "enabled": True,
            "user_matching_mode": "email_link",
            "group_matching_mode": "identifier",
            "consumer_key": google_client_id,
            "consumer_secret": google_client_secret,
        },
    )
    google_source.name = "Google Cloud Identity"
    google_source.provider_type = "google"
    google_source.authentication_flow = default_source_authn
    google_source.enrollment_flow = default_source_enrollment
    google_source.enabled = True
    google_source.user_matching_mode = "email_link"
    google_source.group_matching_mode = "identifier"
    google_source.consumer_key = google_client_id
    google_source.consumer_secret = google_client_secret
    google_source.additional_scopes = "openid email profile"
    source_type = registry.find_type("google")()
    google_source.authorization_url = source_type.authorization_url
    google_source.access_token_url = source_type.access_token_url
    google_source.profile_url = source_type.profile_url
    google_source.oidc_well_known_url = source_type.oidc_well_known_url
    google_source.oidc_jwks_url = source_type.oidc_jwks_url
    google_source.authorization_code_auth_method = source_type.authorization_code_auth_method
    google_source.save()
    google_source_enabled = True

google_source = OAuthSource.objects.filter(slug=google_source_slug, enabled=True).first()
if google_source is not None:
    openvpn_authn_flow = configure_openvpn_google_only_flow(google_source, default_authn_flow)
    openvpn_provider.authentication_flow = openvpn_authn_flow
    openvpn_provider.save(update_fields=["authentication_flow"])
    openvpn_google_only_flow_enabled = True
    openvpn_authentication_flow_slug = openvpn_authn_flow.slug
else:
    openvpn_provider.authentication_flow = default_authn_flow
    openvpn_provider.save(update_fields=["authentication_flow"])

result = {
    "allowed_emails": allowed_emails,
    "google_oauth_redirect_uri": google_redirect_uri,
    "google_source_enabled": google_source_enabled,
    "openvpn_authentication_flow_slug": openvpn_authentication_flow_slug,
    "openvpn_google_only_flow_enabled": openvpn_google_only_flow_enabled,
    "oidc_client_id": teleport_provider.client_id,
    "oidc_client_secret": teleport_provider.client_secret,
    "oidc_issuer_url": f"https://{auth_domain}/application/o/teleport/",
    "openvpn_saml_acs_url": openvpn_saml_acs_url,
    "openvpn_saml_entity_id": openvpn_saml_entity_id,
    "openvpn_saml_idp_issuer": openvpn_saml_idp_issuer,
    "openvpn_saml_metadata_url": f"https://{auth_domain}/application/saml/openvpn-as/metadata/",
    "openvpn_saml_signing_kp": signing_kp.name if signing_kp is not None else None,
    "openvpn_saml_sso_url": f"https://{auth_domain}/application/saml/openvpn-as/sso/binding/redirect/",
    "teleport_domain": teleport_domain,
}

print("AK_BOOTSTRAP_JSON=" + json.dumps(result, sort_keys=True))
PY

server_pod="$(${KUBECTL[@]} -n "$AUTHENTIK_NAMESPACE" get pod -l app.kubernetes.io/name=authentik,app.kubernetes.io/component=server -o jsonpath='{.items[0].metadata.name}')"
if [[ -z "$server_pod" ]]; then
  echo "Unable to locate authentik server pod in namespace $AUTHENTIK_NAMESPACE"
  exit 1
fi

"${KUBECTL[@]}" -n "$AUTHENTIK_NAMESPACE" cp "$workdir/authentik-bootstrap.py" "$server_pod:/tmp/authentik-bootstrap.py" >/dev/null

set +e
raw_output="$(${KUBECTL[@]} -n "$AUTHENTIK_NAMESPACE" exec "$server_pod" -- env \
  AUTH_DOMAIN="$AUTH_DOMAIN" \
  TELEPORT_DOMAIN="$TELEPORT_DOMAIN" \
  AUTHENTIK_ALLOWED_EMAILS="$AUTHENTIK_ALLOWED_EMAILS" \
  OPENVPN_SAML_ENTITY_ID="$OPENVPN_SAML_ENTITY_ID" \
  OPENVPN_SAML_ACS_URL="$OPENVPN_SAML_ACS_URL" \
  OPENVPN_SAML_IDP_ISSUER="$OPENVPN_SAML_IDP_ISSUER" \
  TELEPORT_OIDC_REDIRECT_URL="$TELEPORT_OIDC_REDIRECT_URL" \
  AUTHENTIK_GOOGLE_CLIENT_ID="$AUTHENTIK_GOOGLE_CLIENT_ID" \
  AUTHENTIK_GOOGLE_CLIENT_SECRET="$AUTHENTIK_GOOGLE_CLIENT_SECRET" \
  AUTHENTIK_GOOGLE_SOURCE_SLUG="$AUTHENTIK_GOOGLE_SOURCE_SLUG" \
  sh -lc '/ak-root/.venv/bin/python /manage.py shell < /tmp/authentik-bootstrap.py' 2>&1)"
rc=$?
set -e
if [[ "$rc" -ne 0 ]]; then
  echo "Authentik bootstrap execution failed. Recent output:"
  printf '%s\n' "$raw_output" | tail -n 120
  exit 1
fi

json_payload="$(printf '%s\n' "$raw_output" | sed -n 's/^AK_BOOTSTRAP_JSON=//p' | tail -n1)"
if [[ -z "$json_payload" ]]; then
  echo "Failed to parse Authentik bootstrap output. Recent output:"
  printf '%s\n' "$raw_output" | tail -n 120
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "jq is required locally to parse bootstrap output."
  exit 1
fi

umask 077
bootstrap_json_file="$ROOT_DIR/oracle/iam/authentik-bootstrap.json"
printf '%s\n' "$json_payload" > "$bootstrap_json_file"

OIDC_ISSUER_URL="$(jq -r '.oidc_issuer_url' "$bootstrap_json_file")"
OIDC_CLIENT_ID="$(jq -r '.oidc_client_id' "$bootstrap_json_file")"
OIDC_CLIENT_SECRET="$(jq -r '.oidc_client_secret' "$bootstrap_json_file")"
OPENVPN_SAML_METADATA_URL="$(jq -r '.openvpn_saml_metadata_url' "$bootstrap_json_file")"
GOOGLE_OAUTH_REDIRECT_URI="$(jq -r '.google_oauth_redirect_uri' "$bootstrap_json_file")"

upsert_env "OIDC_ISSUER_URL" "$OIDC_ISSUER_URL"
upsert_env "OIDC_CLIENT_ID" "$OIDC_CLIENT_ID"
upsert_env "OIDC_CLIENT_SECRET" "$OIDC_CLIENT_SECRET"
upsert_env "OPENVPN_SAML_METADATA_URL" "$OPENVPN_SAML_METADATA_URL"
upsert_env "GOOGLE_OAUTH_REDIRECT_URI" "$GOOGLE_OAUTH_REDIRECT_URI"
if [[ -n "$AUTHENTIK_GOOGLE_CLIENT_ID" ]]; then
  upsert_env "AUTHENTIK_GOOGLE_CLIENT_ID" "$AUTHENTIK_GOOGLE_CLIENT_ID"
fi
if [[ -n "$AUTHENTIK_GOOGLE_CLIENT_SECRET" ]]; then
  upsert_env "AUTHENTIK_GOOGLE_CLIENT_SECRET" "$AUTHENTIK_GOOGLE_CLIENT_SECRET"
fi

resolved_host="$(resolve_oracle_host)"
if [[ -n "$resolved_host" ]]; then
  upsert_env "ORACLE_HOST" "$resolved_host"
fi

if ! curl -fsSI "$OIDC_ISSUER_URL.well-known/openid-configuration" >/dev/null; then
  echo "Warning: OIDC discovery endpoint is not reachable yet: $OIDC_ISSUER_URL.well-known/openid-configuration"
fi
if ! curl -fsSI "$OPENVPN_SAML_METADATA_URL" >/dev/null; then
  echo "Warning: SAML metadata endpoint is not reachable yet: $OPENVPN_SAML_METADATA_URL"
fi

echo "Authentik bootstrap applied (k8s mode)."
echo "  OIDC issuer:            $OIDC_ISSUER_URL"
echo "  OIDC client id:         $OIDC_CLIENT_ID"
echo "  OIDC client secret:     [saved to $ENV_FILE]"
echo "  OpenVPN metadata URL:   $OPENVPN_SAML_METADATA_URL"
echo "  Google redirect URI:    $GOOGLE_OAUTH_REDIRECT_URI"
echo "  JSON output:            $bootstrap_json_file"
