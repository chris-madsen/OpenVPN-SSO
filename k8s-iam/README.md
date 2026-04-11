# Kubernetes IAM Stack for Oracle OKE

## Status Update (2026-04-07)
On April 7, 2026, the OKE IAM stack and Authentik runtime state were rechecked from the OpenVPN workflow. `iam-system` workloads are healthy, OpenVPN SAML metadata is published externally, and Authentik policy `allow-openvpn-email-list` is limited to `ilja.rehemae@gmail.com` and `zoe4kar@gmail.com`.

For OpenVPN login path, Authentik now uses a dedicated Google-only authentication flow (`openvpn-google-only-authentication`) without password stage, so OpenVPN users should not see local password form.

Update on April 7, 2026 (latest): Google OAuth credentials in Authentik source were replaced with a valid Web OAuth client (`*.apps.googleusercontent.com`) and bootstrap was re-applied from the OpenVPN project.

Current remaining step is live browser validation of production flow (`Google -> Authentik -> OpenVPN`) for allowlisted users and verification of user-locked profile download in OpenVPN portal.

Additional fix on April 7, 2026: Authentik ingress was updated with larger nginx proxy header buffers to resolve `502 Bad Gateway` / `upstream sent too big header` on long OpenVPN SAML redirect requests.

Additional fix on April 7, 2026: Authentik OpenVPN SAML provider response binding was set to `post` (`sp_binding=post`) to satisfy OpenVPN ACS assertion handling.

Additional fix on April 7, 2026: OpenVPN SP Entity ID alignment was corrected for Access Server runtime behavior. Authentik OpenVPN SAML provider now uses `audience`/`issuer` `https://aws-openvpn-server.abrdns.com/saml/metadata` (not legacy `__saml/sp/metadata`) with ACS `https://aws-openvpn-server.abrdns.com/saml/acs`, which resolves OpenVPN-side assertion validation failures.

Additional fix on April 7, 2026 (current): OpenVPN SAML provider `issuer` in Authentik was corrected to IdP metadata URL (`https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com/application/saml/openvpn-as/metadata/`) while preserving SP-facing `audience=https://aws-openvpn-server.abrdns.com/saml/metadata` and ACS `/saml/acs`. Bootstrap from the OpenVPN project was re-applied, and Authentik metadata now exports this IdP entity ID.

Additional fix on April 7, 2026 (runtime on OpenVPN AS host): despite Authentik-side correction, Access Server was still validating against stale IdP entity `https://aws-openvpn-server.abrdns.com/__saml/sp/metadata`. This produced `Invalid issuer in the Assertion/Response` and downstream `Assertion validation failed`. Re-import from Authentik metadata was executed on host (`sacli SamlConfigureFromMetadata`), and Access Server now stores `auth.saml.0.idp_entityid=https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com/application/saml/openvpn-as/metadata/`.

Additional fix on April 7, 2026 (runtime on OpenVPN AS host): Universal/server-locked profile generation was unblocked by setting `vpn.server.require_client_certificate=false` (default was `true`, causing `Profiles without client certificates are disabled (9422)`).

Additional fix on April 7, 2026 (local client tooling in OpenVPN project): Universal `serverlocked.ovpn` (`NoClientCert`) no longer blocks on interactive `Auth User name:` when using `make vpn-connect`; tooling now bootstraps OpenVPN3 into WEB_AUTH mode automatically and handles disconnect as OpenVPN3 session.

Additional fix on April 7, 2026 (OpenVPN project defaults): default `client/access-server.ovpn` used by local Makefile was replaced with current server-locked (`NoClientCert`) profile, and autologin profiles are now rejected early with explicit guidance.

Additional fix on April 11, 2026 (OpenVPN client tooling): per-user SSO username seeding/prompting/caching was removed from the OpenVPN project Makefile.

Additional fix on April 11, 2026 (runtime on OpenVPN AS): removed dummy `<auth-user-pass>` injection from Access Server `vpn.client.config_text`. Access Server validates that SAML NameID matches the client-provided username, so dummy values caused the OpenVPN AS-side hard failure: `Mismatch between assertion nameID attribute (...) and username provided for authentication 'sso'`. `vpn.client.config_text` now only carries `windows-driver wintun` for Windows routing stability.

Additional fix on April 11, 2026 (Authentik runtime): `zoe4kar@gmail.com` local user was missing which triggered `Welcome to authentik! Please select a username.` after Google login. Ensure allowlist users are pre-provisioned (username=email) via `AUTHENTIK_ALLOWED_EMAILS` bootstrap; runtime state was corrected.

Additional fix on April 11, 2026 (OpenVPN runtime operations): access failures with `LICENSE: maximum concurrent_connections exceeded (2)` were traced to duplicated/stale client sessions from one workstation, not IAM policy denial. OpenVPN AS runtime was drained and restarted to clear stale slots; no policy change was required in this k8s-iam stack.

Additional note on April 11, 2026: final remediation for repeated stale-route/ghost-session behavior was implemented in OpenVPN project local tooling (`Makefile` connect/disconnect flow). No additional Authentik or Kubernetes IAM changes were needed.

Additional fix on April 7, 2026 (OpenVPN client GUI on Linux): companion OpenVPN project host now has OpenVPN 3 GUI client `openvpn3-indicator` installed for WEB_AUTH/SAML with Universal Profile in desktop flow (in addition to CLI).
Additional fix on April 7, 2026 (OpenVPN client GUI runtime): Pop!_OS desktop launcher now starts `openvpn3-indicator` with sanitized environment (`LD_LIBRARY_PATH`, `GIO_EXTRA_MODULES`, `GI_TYPELIB_PATH` unset) to avoid Nix library collisions that produced `AppIndicator not available`.
Additional fix on April 7, 2026 (OpenVPN client GUI SAML UX): local `openvpn3-indicator` behavior for Universal Profile was patched to auto-fill and persist SAML bootstrap credentials per configuration in Secret Storage, reducing manual login/password prompts before browser SSO redirect.
Additional fix on April 7, 2026 (OpenVPN multi-user local flow): for one workstation used with multiple SSO identities, separate local OpenVPN3 configs with per-config keyring username were introduced to prevent `access denied` caused by pre-auth username/SAML NameID mismatch.
Additional fix on April 7, 2026 (Authentik Google source login): bootstrap now sets Google source `user_matching_mode=email_link` and pre-provisions allowlist users by email to prevent source-conflict deny on allowed users (`authenticate with the source you've previously signed up with`).
Additional runtime fix on April 7, 2026 (Authentik user cleanup): stale local Authentik user for `zoe4kar@gmail.com` without OAuth source binding was removed so Google sign-in can enroll/link correctly.
Additional cleanup on April 7, 2026 (OpenVPN local client state): machine-specific OpenVPN3 profile split and stored indicator Auth entries were removed on the operator host to keep identity handling server-side and policy-driven.
Additional fix on April 7, 2026 (Authentik first-login UX): allowlisted user pre-provisioning was restored after cleanup so first Google login does not prompt `Please select a username.` for OpenVPN users.
Clarification on April 7, 2026 (Universal Profile behavior): OpenVPN Access Server `server-locked` profile with SAML includes credential bootstrap step client-side by design before browser SSO completes; this is global behavior, not user-specific drift.
Operational model on April 7, 2026: user onboarding for OpenVPN access is centralized via `AUTHENTIK_ALLOWED_EMAILS` + `make oracle-authentik-bootstrap`, without per-machine repository hardcoding.
Additional fix on April 7, 2026 (runtime + IaC alignment): OpenVPN portal offer was switched to user-locked profile as default (`server_locked=false`, `user_locked=true`) to avoid manual username/password bootstrap prompts in desktop clients while keeping SAML flow.
Additional rollback on April 7, 2026 (runtime + IaC alignment): by request, OpenVPN portal offer was switched back to Universal/server-locked (`server_locked=true`, `user_locked=false`).
Additional clarification on April 7, 2026 (validated Access Server behavior): live server checks confirmed that server-locked/generic profiles include `auth-user-pass`, while user-locked profiles do not. This is Access Server behavior, not Authentik policy drift.
Additional rollback on April 7, 2026 (operator host local UX workarounds): temporary local `openvpn3-indicator` auto-fill changes and per-user profile split were removed to keep behavior aligned with upstream Access Server profile semantics.
Additional fix on April 7, 2026 (final selected mode): runtime and IaC were switched back to user-locked profile download as the supported client mode, avoiding manual username/password bootstrap prompts in end-user VPN clients.
Additional fix on April 10, 2026 (runtime + IaC from OpenVPN stack): Windows client routing was hardened by setting Access Server `vpn.client.config_text` with `windows-driver wintun` and server push directives `redirect-gateway def1 bypass-dhcp` plus `route-metric 1` in `vpn.server.config_text`. Runtime change was applied on AWS OpenVPN host and persisted in OpenVPN IaC template to survive redeploys.

Current remaining steps:
- Re-test browser login for both allowlisted Google users.
- Confirm OpenVPN portal shows downloadable user-locked profile after SSO login and client connects without manual username/password prompt.
- If OpenVPN still returns `Assertion validation failed` in an existing browser session, retry in fresh incognito first, then refresh OpenVPN AS SAML config from Authentik metadata on the AWS host (`sacli SamlConfigureFromMetadata`) to sync IdP cert/entity values.

This project is the Kubernetes-native replacement for the older host-level `oracle/iam` stack.

It contains pinned upstream chart overrides and supporting manifests for:
- `cert-manager`
- `ingress-nginx`
- `authentik`
- `teleport-cluster`
- `external-dns` (optional, for automatic DNS sync)

## Pinned upstream versions
- `jetstack/cert-manager` `v1.20.1`
- `ingress-nginx/ingress-nginx` `4.15.1`
- `authentik/authentik` `2026.2.1`
- `teleport/teleport-cluster` `18.7.3`

## Layout
- `cert-manager/values.yaml`: low-noise cert-manager install values
- `ingress-nginx/values.yaml.tmpl`: ingress controller values (hostPort 80/443 + ExternalDNS NodeExternalIP hints)
- `templates/cluster-issuer-http01.yaml.tmpl`: HTTP-01 ClusterIssuer for Let's Encrypt
- `manifests/namespaces.yaml`: namespace bootstrap
- `manifests/authentik-redis.yaml.tmpl`: small in-cluster Redis for Authentik cache/queue
- `authentik/values.yaml.tmpl`: non-secret Authentik values
- `authentik/authentik-config.secret.yaml.example`: required Authentik secret manifest example
- `authentik/bootstrap-plan.md`: desired post-Helm Authentik provider/source/application state
- `teleport/values.yaml.tmpl`: baseline Teleport Community values with local auth + MFA
- `teleport/teleport-data-pvc.yaml.tmpl`: explicit PVC for Teleport state
- `teleport/values.enterprise-oidc.yaml.example`: optional Enterprise-only overlay for OIDC via Authentik
- `teleport/authentik-oidc.connector.yaml.example`: optional Enterprise-only connector resource example
- `external-dns/values.yaml.tmpl`: optional ExternalDNS values (Webhook provider)
- `external-dns/cloudns-config.secret.yaml.example`: ClouDNS webhook credentials secret example
- `docs/adr/0001-external-dns-management.md`: rationale and migration path for DNS control plane

## Important constraints
- `Teleport` OIDC/SAML login is not configured in the baseline chart values here. The baseline is Community-friendly: local auth + MFA.
- The Enterprise-only OIDC overlay is kept separately on purpose so we do not pretend Community can do something it cannot.
- `Authentik` still needs PostgreSQL and Redis. PostgreSQL is handled by the official Authentik chart subchart, Redis is handled here by a small supporting manifest.
- `ingress-nginx` is included because Authentik needs public HTTPS for Google/OIDC/SAML callbacks and admin access.
- `IAM_NAMESPACE` is fixed to `iam-system` for all manifests and Helm releases in this stack.

## Minimal workflow
1. Copy `.env.example` to `.env` and adjust domains, email, storage classes.
2. Copy `authentik/authentik-config.secret.yaml.example` to `authentik/authentik-config.secret.yaml` and fill secrets.
3. Render manifests:
   ```bash
   make render
   ```
4. Template charts locally:
   ```bash
   make template-authentik
   make template-teleport
   ```
5. Apply in order:
   ```bash
   make apply-namespaces
   make apply-cert-manager
   make apply-ingress-nginx
   make apply-cluster-issuer
   make apply-authentik-secret
   make apply-authentik-redis
   make apply-authentik
   make apply-teleport
   ```
6. Optional: sync DNS records for Authentik/Teleport to the current ingress LB IP:
   ```bash
   CLOUDNS_AUTH_ID=... CLOUDNS_AUTH_PASSWORD=... CLOUDNS_ZONE=aws-openvpn-server.abrdns.com \
   make cloudns-sync-iam-dns
   ```
7. Optional (recommended): install ExternalDNS for continuous DNS reconciliation:
   ```bash
   cp external-dns/cloudns-config.secret.yaml.example external-dns/cloudns-config.secret.yaml
   # fill CLOUDNS_AUTH_PASSWORD (and auth id if needed)
   CLOUDNS_ZONE=aws-openvpn-server.abrdns.com EXTERNALDNS_TXT_OWNER_ID=oracle-oke \
   make apply-external-dns
   ```

## Notes
- Teleport is configured with `proxyListenerMode=multiplex` and a dedicated PVC, so it can sit behind one public `443` endpoint.
- Authentik ingress expects `ingress-nginx` and a working `ClusterIssuer`.
- Teleport is exposed through `ingress-nginx` using TLS passthrough, so `TELEPORT_DOMAIN` must resolve to the `ingress-nginx` LoadBalancer.
- `AUTH_DOMAIN` must resolve to the same `ingress-nginx` LoadBalancer because Authentik certificates use cert-manager HTTP-01.
- Cilium/eBPF datapath does not change ACME validation routing rules: DNS still needs to point to the LB handling that challenge type.
- `make cloudns-sync-iam-dns` derives the current LB IP from `ingress-nginx-controller` and updates `AUTH_DOMAIN` + `TELEPORT_DOMAIN` in ClouDNS (no IP hardcode).
- ExternalDNS support here uses the official `external-dns` chart with the `webhook` provider and `rwunderer/external-dns-cloudns-webhook`.
- ExternalDNS watches both `Ingress` and `Service`; ingress-nginx service annotations publish `AUTH_DOMAIN` and `TELEPORT_DOMAIN` against the current node `ExternalIP`.
- ClouDNS API allowlist must include the Oracle worker egress IP, otherwise ExternalDNS webhook returns HTTP 500.
- Why not `external-dns-operator` here: see [docs/adr/0001-external-dns-management.md](docs/adr/0001-external-dns-management.md).

## OpenVPN SSO Integration (User-facing)

This stack provides Authentik as the IdP used by OpenVPN Access Server.

OpenVPN user login URLs:
- OpenVPN Client Web UI: `https://aws-openvpn-server.abrdns.com`
- Authentik host: `https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com`
- OpenVPN SAML metadata on Authentik: `https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com/application/saml/openvpn-as/metadata/`
- OpenVPN SAML SSO endpoint on Authentik: `https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com/application/saml/openvpn-as/sso/binding/redirect/`

Access model:
- Google/Cloud Identity is configured as OAuth source `google` in Authentik.
- OpenVPN AS trusts only Authentik SAML for user auth.
- OpenVPN access is restricted by Authentik policy `allow-openvpn-email-list`.
- OpenVPN Authentik login flow is Google-only (no local password form on OpenVPN SSO path).
- `Permission denied` after successful Google login usually means authorization deny by allowlist policy (user email not in `ilja.rehemae@gmail.com`, `zoe4kar@gmail.com`).
