# ADR-0001: External DNS Management Strategy

## Status
Accepted

## Date
2026-04-06

## Context
We need automated DNS reconciliation for IAM ingress records (`AUTH_DOMAIN`, `TELEPORT_DOMAIN`) in a vanilla Kubernetes cluster on Oracle OKE, using ClouDNS as authoritative DNS.

The stack must stay fully as-code, scalable, and maintainable.

## Decision
Use:
- `external-dns` official chart as the controller runtime
- `webhook` provider
- `rwunderer/external-dns-cloudns-webhook` for ClouDNS API integration

Do not use `external-dns-operator` in the current stack.

## Why this decision
1. Current DNS provider is ClouDNS. This is supported today through webhook-based `external-dns`, already codified in this repo.
2. Available `external-dns-operator` implementations are primarily OpenShift-oriented and provider-scoped; they do not provide a clear production path for our current ClouDNS webhook setup in this vanilla OKE stack.
3. For this environment, operator adoption would add moving parts without reducing risk or operational burden right now.

## Long-term scaling path
1. Keep DNS reconciliation declarative via this repo (`values + secrets + Make targets`).
2. Migrate to operator-based DNS control plane when one of these becomes true:
   - we move to a provider with first-class operator support (e.g., Route53/CloudDNS/AzureDNS/Infoblox),
   - or we standardize on an operator that supports webhook/custom providers in a stable way for vanilla Kubernetes.
3. If/when we adopt a cluster GitOps operator (Flux/Argo), wrap this component as a managed `HelmRelease/Application` to keep the same runtime while improving fleet-level rollout control.

## Consequences
Positive:
- Works now with ClouDNS and current cluster.
- No manual DNS IP patching once allowlist is correct.
- Fully reproducible and versioned in Git.

Trade-offs:
- Not a dedicated DNS operator CRD workflow yet.
- ClouDNS API allowlist still required for node egress IP.
