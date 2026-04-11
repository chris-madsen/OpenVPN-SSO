# OpenTofu: OpenVPN Access Server on AWS (us-east-1)

## Status Update (2026-04-07)
On April 7, 2026, the OpenVPN + Authentik integration was reconciled and verified at runtime. OpenVPN Access Server is configured for SAML against Authentik (`auth.module.type=saml`) with local password auth disabled (`auth.local.0.enable=false`). The intended architecture is active: Google/Cloud Identity is upstream, Authentik is the single IdP/policy layer, and OpenVPN trusts only Authentik.

Access policy is restricted to two users only: `ilja.rehemae@gmail.com` and `zoe4kar@gmail.com`. OpenVPN Client Web is configured to offer user-locked profiles by default (`autologin=false`, `server_locked=false`, `user_locked=true`, default user `prop_autologin=false`) with client cert requirement disabled (`vpn.server.require_client_certificate=false`), and these defaults are persisted in IaC at `templates/openvpn-user-data.sh.tftpl`.

The OpenVPN SAML provider in Authentik uses a dedicated Google-only flow (`openvpn-google-only-authentication`) that removes password login from the OpenVPN path.

Update on April 7, 2026 (latest): Authentik Google source credentials were replaced with a valid Web OAuth client (`830480222263-tvqiaqd5a2l3knb2hvvpeipau88jrpqj.apps.googleusercontent.com`) and bootstrap was re-applied successfully (`make oracle-authentik-bootstrap`).

Current remaining step is browser end-to-end validation of login flow (`OpenVPN -> Authentik -> Google -> Authentik -> OpenVPN`) for allowlisted users and confirmation that the portal download is user-locked profile without manual username/password prompt.

Additional fix on April 7, 2026: intermittent `502 Bad Gateway` on Authentik SAML SSO endpoint was fixed by increasing ingress-nginx proxy header buffers on Authentik ingress (`proxy-buffer-size`, `proxy-buffers-number`, `proxy-busy-buffers-size`). The previously failing long SAML redirect request now returns `302` (no gateway error).

Additional fix on April 7, 2026: OpenVPN SAML provider binding in Authentik was switched to `post` (`sp_binding=post`) to match Access Server ACS expectations and avoid `SAML authentication failed: assertion method is not supported`.

Additional fix on April 7, 2026: OpenVPN SP Entity ID mismatch was corrected in Authentik. Access Server sends `Issuer=https://aws-openvpn-server.abrdns.com/saml/metadata` in live AuthnRequest, so Authentik provider `audience` and `issuer` were updated to the same `/saml/metadata` value (instead of legacy `__saml/sp/metadata`) to resolve `SAML authentication failed: Assertion validation failed`.

Additional fix on April 7, 2026 (current): Authentik OpenVPN SAML provider `issuer` was corrected back to IdP identity (`https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com/application/saml/openvpn-as/metadata/`), while keeping OpenVPN SP values on `audience=https://aws-openvpn-server.abrdns.com/saml/metadata` and `acs_url=https://aws-openvpn-server.abrdns.com/saml/acs`. Bootstrap was re-applied (`scripts/oracle_authentik_bootstrap.sh`) and live metadata now publishes IdP entity ID as Authentik metadata URL.

Additional fix on April 7, 2026 (runtime on AWS host): OpenVPN Access Server still had stale SAML IdP entity in its own config (`auth.saml.0.idp_entityid=https://aws-openvpn-server.abrdns.com/__saml/sp/metadata`), which caused live errors `Invalid issuer in the Assertion/Response` and `SAML authentication failed: Assertion validation failed`. On-host re-import was executed via `sacli SamlConfigureFromMetadata`, and `auth.saml.0.idp_entityid` is now `https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com/application/saml/openvpn-as/metadata/`.

Additional fix on April 7, 2026 (runtime on AWS host): Universal/server-locked profile generation was blocked by default `vpn.server.require_client_certificate=true` (`ERROR: Profiles without client certificates are disabled (9422)`). The setting was changed to `false`, Access Server restarted, and `sacli --user ilja.rehemae@gmail.com --profile_type server-locked AddProfileToken` now succeeds.

Additional fix on April 7, 2026 (local tooling): `make vpn-connect` and `make vpn-disconnect` were updated for WEB_AUTH profiles (OpenVPN3 SSO flow). `vpn-connect` no longer falls through to legacy OpenVPN2 after starting an OpenVPN3 session, and `vpn-disconnect` now has fallback cleanup for active OpenVPN3 sessions even when config-name matching is inconsistent.

Additional fix on April 7, 2026 (local tooling): Universal/server-locked profiles (`NoClientCert`) can trigger an interactive username/password bootstrap prompt in `openvpn3` before WEB_AUTH. This repo no longer implements any auto-seeding workaround for that flow; the supported end-user mode is user-locked profiles downloaded from the portal.

Additional fix on April 7, 2026 (local tooling/default profile): repository default profile `client/access-server.ovpn` was rotated from obsolete `AUTOLOGIN` to current server-locked (`NoClientCert`) profile. `make vpn-connect` now also fails fast with a clear message if an old autologin profile is passed.

Additional fix on April 11, 2026 (local tooling): removed per-user SSO username seeding/prompting/caching from `make vpn-connect`.

Additional fix on April 11, 2026 (runtime + IaC): removed dummy `<auth-user-pass>` injection from Access Server `vpn.client.config_text`. Access Server enforces SAML NameID == provided username during SSO, and dummy credentials caused hard failure: `Mismatch between assertion nameID attribute (...) and username provided for authentication 'sso'`. `vpn.client.config_text` now only carries `windows-driver wintun` (Windows route metric stability).

Additional fix on April 11, 2026 (Authentik runtime): `zoe4kar@gmail.com` local user was missing which triggered `Welcome to authentik! Please select a username.` after Google login. Local allowlist users are now expected to be pre-provisioned (username=email) via `AUTHENTIK_ALLOWED_EMAILS` bootstrap; runtime state was corrected.

Additional fix on April 11, 2026 (runtime incident response): intermittent `AUTH_FAILED ... LICENSE: maximum concurrent_connections exceeded (2)` was caused by duplicated/stale OpenVPN3 local sessions for the same profile on one workstation. Access Server side was drained (`DisconnectUser`/service restart), stale local OpenVPN3 worker was terminated, and local stale `tun` routes were cleaned.

Additional fix on April 11, 2026 (local tooling stability): `make vpn-connect` session matching for OpenVPN3 was hardened to avoid duplicate sessions for the same config path (path matching now tolerates minor formatting differences in `openvpn3 sessions-list` output). Re-running `make vpn-connect` now reuses existing session instead of creating parallel connections.

Additional fix on April 11, 2026 (local tooling cleanup): `make vpn-disconnect` for OpenVPN3 now performs orphan cleanup even when no session is listed (kills orphan `openvpn3-service-client` workers, removes stale `tun*` links/routes, and removes leftover endpoint host-routes derived from profile `remote` hosts). This prevents ghost server-side connections and removes stale endpoint route entries from local routing table.

Additional fix on April 7, 2026 (local Linux GUI): OpenVPN 3 GUI client `openvpn3-indicator` was installed system-wide (`/usr/local/bin/openvpn3-indicator`) to support WEB_AUTH/SAML flow with Universal Profile outside CLI Make targets.
Additional fix on April 7, 2026 (local Linux GUI runtime): on Pop!_OS + Nix environment, `openvpn3-indicator` failed with `AppIndicator not available` due Nix-injected `LD_LIBRARY_PATH`/`GIO_EXTRA_MODULES`; desktop launcher and autostart now run indicator with these vars unset to force compatible system libraries.
Additional fix on April 7, 2026 (local Linux GUI SAML UX): local `openvpn3-indicator` patching experiments were attempted during Universal Profile troubleshooting and later rolled back to keep behavior upstream. Current approach avoids client-side credential bootstrap by using user-locked profiles.
Additional fix on April 7, 2026 (multi-user local management): temporary per-machine identity-specific OpenVPN3 configs were attempted and later removed to avoid hardcoding/machine-specific coupling.
Additional fix on April 7, 2026 (Authentik Google source/login deny): OpenVPN Authentik bootstrap now configures Google source `user_matching_mode=email_link` (instead of `username_link`) and pre-provisions allowlisted local users by email. This removes source-link conflicts like `Request to authenticate with Google Cloud Identity has been denied. Please authenticate with the source you've previously signed up with.` for allowlisted users.
Additional runtime fix on April 7, 2026 (Authentik user cleanup): stale local Authentik user object for `zoe4kar@gmail.com` (without OAuth source connection) was deleted so first Google login can recreate/link user cleanly under source policy.
Additional cleanup on April 7, 2026 (local client state): temporary per-machine OpenVPN3 profile split (`aws-vpn-ilja`/`aws-vpn-zoe`) and stored `openvpn3-indicator` Auth credentials were removed; local flow returned to generic profile usage to avoid machine-specific identity coupling.
Additional fix on April 7, 2026 (Authentik first-login UX): allowlisted user pre-provisioning was restored after cleanup to prevent `Welcome to authentik! Please select a username.` during first Google SSO login (for example `zoe4kar@gmail.com`).
Clarification on April 7, 2026 (Universal Profile behavior): Access Server server-locked profiles (`NoClientCert` / Universal) require client credential phase by design (username/password bootstrap) before SAML web authentication. This is expected for all users and all machines, not a per-user misconfiguration.
Operational model on April 7, 2026: onboarding a new VPN user now requires only adding email to `AUTHENTIK_ALLOWED_EMAILS` and re-running `make oracle-authentik-bootstrap`; no per-device hardcoded repository settings are required.
Additional fix on April 7, 2026 (runtime + IaC): portal profile offer was switched from server-locked to user-locked (`cs.cws_ui_offer.server_locked=false`, `cs.cws_ui_offer.user_locked=true`) to remove the login/password bootstrap prompt in OpenVPN clients while keeping SAML web authentication.
Additional rollback on April 7, 2026 (runtime + IaC): by request, portal profile offer was returned to Universal/server-locked (`cs.cws_ui_offer.server_locked=true`, `cs.cws_ui_offer.user_locked=false`).
Additional clarification on April 7, 2026 (validated behavior): Access Server 3.1.0 server-locked/generic profiles generated by the portal and REST API both include `auth-user-pass`; user-locked profiles do not. This was re-verified against live generated profiles and matches OpenVPN documentation for server-locked profiles.
Additional rollback on April 7, 2026 (local client tooling): temporary `openvpn3-indicator` auto-fill patch and per-user local OpenVPN3 profile split were removed; current client behavior is unmodified upstream behavior plus generic local cleanup only.
Additional fix on April 7, 2026 (final selected mode): by request, deployment returned to user-locked profile download as the supported mode for end users. Runtime and IaC are aligned on `cs.cws_ui_offer.server_locked=false`, `cs.cws_ui_offer.user_locked=true`.
Additional fix on April 10, 2026 (runtime + IaC, Windows routing): Access Server now enforces Windows-friendly client/server directives for full-tunnel route priority. Applied settings are `vpn.client.config_text` with `windows-driver wintun` and `vpn.server.config_text` with `push "redirect-gateway def1 bypass-dhcp"` + `push "route-metric 1"`. These are persisted in IaC at `templates/openvpn-user-data.sh.tftpl`.

Current remaining steps:
- Browser validation for both allowlisted users end-to-end (`OpenVPN -> Authentik -> Google -> Authentik -> OpenVPN`).
- Validate that the portal now offers download of user-locked profile and that OpenVPN Connect imports/connects without manual username/password prompt.
- If `Assertion validation failed` still appears in an existing browser session, run in a fresh incognito window first, then (if needed) re-run metadata re-import on OpenVPN AS host to refresh IdP cert/entity:
  - `podman exec openvpn-as /bin/bash -lc 'sacli --url "https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com/application/saml/openvpn-as/metadata/" SamlConfigureFromMetadata && sacli -k "auth.module.type" -v "saml" ConfigPut && sacli -k "auth.local.0.enable" -v "false" ConfigPut && sacli start'`

This stack creates:
- dedicated VPC + dual-stack public subnet + IGW + route table
- Ubuntu EC2 (`t4g.micro` by default, arm64)
- OpenVPN Access Server (container) managed by `systemd` (`openvpn-access-server.service`, `Restart=always`)
- Access Server container runs in host network mode (stable IPv6 routing/NAT6)
- Access Server ACME web cert from built-in ACME client (domain via `access_server_acme_domain`, or IP fallback)
- `systemd` slice limits for Access Server (`vpn-access.slice`)
- host firewall (`ipset` + `iptables/ip6tables`) that allows SSH and Access Server ports only from Estonia public ranges
- Security Group per-port CIDR controls (`access_server_*_allowed_*`) for staged hardening without lockout
- bootstrap of Access Server full-tunnel defaults via `sacli`:
  - `vpn.client.routing.reroute_gw=true`
  - `vpn.client.routing.reroute_dns=true`
  - `vpn.server.routing.private_access=nat`
  - `vpn.routing6.enable=true`
  - `vpn.client.routing6.reroute_gw=true`
  - `vpn.server.nat6=true`, `vpn.server.nat6.masquerade=true`
  - `vpn.server.daemon.vpn_network6.0=<access_server_vpn_network6>`

## Why host firewall for Estonia allow-list
AWS Security Group quotas are too small for the full Estonia list in strict CIDR mode.
Current collapsed list size: `427` IPv4 + `168` IPv6.
Therefore, SG is broad and strict Estonia filtering is enforced on the instance itself.

## Requirements
- OpenTofu >= 1.6.0
- AWS CLI profile with permissions for EC2/VPC/EIP/KeyPair
- local public key available at `~/.ssh/id_rsa.pub`

## Deploy

```bash
export AWS_PROFILE=zoja
export TF_VAR_cloudflare_api_token=<token-with-zone-dns-edit>
cd /media/ilja/DATA/algo/openVPN
tofu init
tofu plan
tofu apply -auto-approve
```

## Post-deploy
1. Access Server URLs:
   ```bash
   tofu output -raw access_server_admin_url
   tofu output -raw access_server_client_url
   tofu output -raw access_server_udp_endpoint
   ```
2. SSH:
   ```bash
   tofu output -raw ssh_command
   ```
3. Download user profile `.ovpn` from Access Server client UI (`/`) and connect locally:
   ```bash
   make vpn-connect OVPN_CONFIG=/path/to/downloaded/profile.ovpn
   make vpn-disconnect OVPN_CONFIG=/path/to/downloaded/profile.ovpn
   ```
   `make vpn-connect` also pins DNS resolvers on `tun0` via `resolvectl`, so DNS queries follow the VPN tunnel.
4. If you use ClouDNS for `access_server_acme_domain`, keep `A` and `AAAA` synced to current EC2 outputs:
   ```bash
   CLOUDNS_AUTH_ID=... CLOUDNS_AUTH_PASSWORD=... CLOUDNS_ZONE=aws-openvpn-server.abrdns.com \
   make cloudns-sync-openvpn-dns
   ```
   If you set `access_server_acme_alt_domain` on the same zone, sync that host too:
   ```bash
   CLOUDNS_AUTH_ID=... CLOUDNS_AUTH_PASSWORD=... CLOUDNS_ZONE=aws-openvpn-server.abrdns.com \
   CLOUDNS_HOST=acme make cloudns-sync-openvpn-dns
   ```

## User Login (Google SSO via Authentik)

This is the canonical user flow for VPN access.

Allowed users:
- `ilja.rehemae@gmail.com`
- `zoe4kar@gmail.com`

URLs:
- OpenVPN Client Web UI: `https://aws-openvpn-server.abrdns.com`
- OpenVPN Admin UI (admins only): `https://aws-openvpn-server.abrdns.com:943/admin`
- Authentik SSO entry used by OpenVPN: `https://auth.ci-20260405-023451.aws-openvpn-server.abrdns.com/application/saml/openvpn-as/sso/binding/redirect/`

How to login and get VPN profile:
1. Open `https://aws-openvpn-server.abrdns.com`.
2. You are redirected to Authentik SAML login.
3. In Authentik, click Google login (source `google` / `Google Cloud Identity`).
   Password form must not be shown for OpenVPN login path.
4. Authenticate with one of the allowlisted Google accounts.
5. After redirect back to OpenVPN Client Web UI, download the user-locked client profile (not autologin profile).
6. Import the downloaded profile into OpenVPN Connect client and connect.

Expected behavior:
- Allowlisted Google accounts are granted access.
- Any non-allowlisted account is denied by Authentik policy `allow-openvpn-email-list`.
- If Authentik shows local username/password for OpenVPN login, re-apply bootstrap:
  - `cd /media/ilja/DATA/algo/openVPN && make oracle-authentik-bootstrap`
- If Google returns `Error 401: invalid_client` / `The OAuth client was not found`:
  - Authentik is using an invalid client id (typically a UUID from `gcloud iam oauth-clients`).
  - Set `AUTHENTIK_GOOGLE_CLIENT_ID` to a real Web OAuth client id ending with `.apps.googleusercontent.com`.
  - Set matching `AUTHENTIK_GOOGLE_CLIENT_SECRET`.
  - Re-apply: `cd /media/ilja/DATA/algo/openVPN && make oracle-authentik-bootstrap`
- If Authentik/OpenVPN shows `Permission denied` after Google login:
  - Authentication can still be successful, but authorization is denied by OpenVPN app policy.
  - Only these emails are allowed: `ilja.rehemae@gmail.com`, `zoe4kar@gmail.com`.
  - If browser auto-selects another Google identity (for example `ilja.rehemae@ci-20260405-023451.aws-openvpn-server.abrdns.com`), access is correctly denied.
- If OpenVPN shows `SAML authentication failed: Assertion validation failed`:
  - Verify Authentik OpenVPN provider values exactly match Access Server runtime request:
    - `acs_url = https://aws-openvpn-server.abrdns.com/saml/acs`
    - `audience = https://aws-openvpn-server.abrdns.com/saml/metadata`
    - `issuer = https://aws-openvpn-server.abrdns.com/saml/metadata`
    - `sp_binding = post`
  - Re-apply bootstrap: `cd /media/ilja/DATA/algo/openVPN && make oracle-authentik-bootstrap`

## SSO Architecture (Current)

Implemented architecture:
- `Google / Cloud Identity` is the upstream identity source.
- `authentik` is the single IdP and policy decision point for internal apps.
- `OpenVPN Access Server` uses `SAML` against Authentik (not direct Google SAML/OIDC).

Implementation details currently in runtime:
- OpenVPN AS auth mode: `auth.module.type=saml`, `auth.local.0.enable=false`.
- OpenVPN AS IdP endpoints point to Authentik (`/application/saml/openvpn-as/...`).
- Authentik has OAuth source `google` enabled and OpenVPN app policy allowlist restricted to:
  - `ilja.rehemae@gmail.com`
  - `zoe4kar@gmail.com`
- OpenVPN SAML provider in Authentik uses flow `openvpn-google-only-authentication`:
  - `IdentificationStage` sources: `['google']`
  - no password stage in this OpenVPN-specific flow.

## Oracle IAM (Authentik + Teleport)
After Oracle NixOS deploy, bootstrap Authentik providers/apps and Teleport OIDC connector:
```bash
make oracle-authentik-bootstrap
make oracle-teleport-oidc
```
`oracle-authentik-bootstrap` writes OIDC settings back into `oracle/iam/.env` and stores JSON output in `oracle/iam/authentik-bootstrap.json`.

## Oracle OKE IAM (Kubernetes-native)
For the Kubernetes-native replacement of the host-level Oracle IAM stack, see:
`/media/ilja/DATA/algo/openVPN/k8s-iam`

That project contains pinned upstream Helm values and supporting manifests for:
- `cert-manager`
- `ingress-nginx`
- `authentik`
- `teleport-cluster`

## Notes
- Free Tier model changed for accounts created after July 15, 2025.
- Public IPv4/EIP are billed separately.
- `t4g.micro` is arm64; if you switch to x86 use `instance_type = "t3.micro"` and `cpu_architecture = "x86_64"`.
- Google SSO (SAML) is configured automatically only when you provide:
  - `access_server_enable_google_sso = true`
  - preferred: `access_server_saml_metadata_url` (auto-import via `sacli SamlConfigureFromMetadata`)
  - fallback manual fields: `access_server_saml_idp_entity_id`, `access_server_saml_signon_endpoint`, `access_server_saml_idp_cert_pem`
- For a trusted browser certificate on Access Server web UI, set:
  - `access_server_acme_domain = "<your-fqdn>"` (for example `aws-openvpn-server.abrdns.com`)
  - optional: `access_server_acme_alt_domain = "<second-fqdn>"` (for example `acme.aws-openvpn-server.abrdns.com`) to bypass LE exact-set lockouts on frequent rebuilds
  - `access_server_acme_profile = ""` (use default LE domain profile; keep `shortlived` for IP cert mode)
- Optional Cloudflare DNS can be enabled with:
  - `cloudflare_enabled = true`
  - `TF_VAR_cloudflare_api_token` environment variable
  - `cloudflare_zone_id`
  - `cloudflare_record_name`

## Staged Hardening (Safe)
1. Keep `22` and `943` public until Teleport reverse tunnel access is verified.
2. Deploy Teleport proxy on Oracle and Teleport node on AWS.
3. Verify SSH to AWS via Teleport.
4. Close public SSH in AWS SG:
   - `ssh_allowed_cidrs = []`
   - `ssh_allowed_ipv6_cidrs = []`
5. Close public Access Server admin UI in AWS SG:
   - `access_server_admin_allowed_cidrs = []`
   - `access_server_admin_allowed_ipv6_cidrs = []`
