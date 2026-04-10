# Oracle IAM Stack (Authentik + Teleport) without Terraform instance recreate

This directory contains as-code deployment assets for the existing Oracle Free instance.

## Scope
- Does **not** recreate or mutate Oracle instance via Terraform.
- Applies a declarative NixOS overlay via `nixos-rebuild` (no Terraform instance recreate).
- Runs Authentik (podman containers) as `systemd` services.
- Runs Caddy for TLS on `https://auth.<domain>`.
- Runs Teleport auth/proxy via NixOS `services.teleport`.
- Enforces `iam.slice` resource limits for IAM services.

## Files
- `.env.example`: deployment parameters
- `systemd/*.service`: services for Authentik/Caddy/Teleport
- `templates/Caddyfile.tmpl`: Authentik reverse proxy
- `templates/teleport.yaml.tmpl`: Teleport config template
- `templates/teleport-oidc.yaml.tmpl`: Teleport OIDC connector template

## Deploy
1. Copy `.env.example` to `.env` and adjust values.
2. Run:
   ```bash
   cd /media/ilja/DATA/algo/openVPN
   bash scripts/oracle_iam_nixos_apply.sh oracle/iam/.env
   ```

## OIDC (Teleport <- Authentik)
Bootstrap Authentik providers/apps (Teleport OIDC + OpenVPN SAML + optional Google source):
```bash
cd /media/ilja/DATA/algo/openVPN
bash scripts/oracle_authentik_bootstrap.sh oracle/iam/.env
```

This writes:
- `OIDC_ISSUER_URL`
- `OIDC_CLIENT_ID`
- `OIDC_CLIENT_SECRET`
- `OPENVPN_SAML_METADATA_URL`
- `GOOGLE_OAUTH_REDIRECT_URI`

Then apply connector:
```bash
bash scripts/oracle_teleport_apply_oidc.sh oracle/iam/.env
```

## AWS node join
1. Create node token:
   ```bash
   bash scripts/oracle_teleport_issue_node_token.sh oracle/iam/.env
   ```
2. Put token into `.env` as `TELEPORT_NODE_TOKEN` and set `AWS_HOST`, `AWS_SSH_USER`, `AWS_SSH_KEY`, `TELEPORT_PROXY_ADDR`.
3. Deploy node service:
   ```bash
   bash scripts/aws_teleport_node_deploy.sh oracle/iam/.env
   ```
