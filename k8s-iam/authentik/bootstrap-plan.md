# Authentik Bootstrap Plan

This file documents the logical state that should be applied after the Helm release is healthy.

## Google Cloud Identity source
- Type: OAuth source (`google`)
- Slug: `google-cloud-identity`
- Redirect URI pattern:
  - `https://<auth-domain>/source/oauth/callback/google-cloud-identity/`
- Purpose:
  - upstream identity source for Authentik users
  - broker for downstream SAML/OIDC apps

## Teleport provider
- Type: OAuth2 / OIDC provider
- Slug/Application: `teleport`
- Redirect URI pattern:
  - `https://<teleport-domain>/v1/webapi/oidc/callback`
- Scopes:
  - `openid`
  - `email`
  - `profile`

## OpenVPN Access Server provider
- Type: SAML provider
- Slug/Application: `openvpn-as`
- SP Entity ID pattern:
  - `https://<openvpn-host>/__saml/sp/metadata`
- ACS URL pattern:
  - `https://<openvpn-host>/__saml/sp/assert`
- NameID mapping:
  - user email

## Allowed users
Current intended users:
- `ilja.rehemae@gmail.com`
- `zoe4kar@gmail.com`

## Source of truth
The older host-level bootstrap automation is here:
- `/media/ilja/DATA/algo/openVPN/scripts/oracle_authentik_bootstrap.sh`
- `/media/ilja/DATA/algo/openVPN/oracle/iam/authentik-bootstrap.json`

When we switch fully to the Kubernetes-native stack, this bootstrap should be reimplemented against the in-cluster Authentik API/job path instead of the old podman-on-host path.
