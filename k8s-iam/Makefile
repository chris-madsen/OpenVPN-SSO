SHELL := /usr/bin/env bash
.SHELLFLAGS := -euo pipefail -c
ROOT_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
HELM_DIR := $(ROOT_DIR)/.helm
RENDERED_DIR := $(ROOT_DIR)/rendered

-include $(ROOT_DIR)/.env
export

CERT_MANAGER_CHART_VERSION ?= v1.20.1
INGRESS_NGINX_CHART_VERSION ?= 4.15.1
AUTHENTIK_CHART_VERSION ?= 2026.2.1
TELEPORT_CLUSTER_CHART_VERSION ?= 18.7.3
EXTERNAL_DNS_CHART_VERSION ?= 1.20.0
DEFAULT_PRIVATE_KUBECONFIG := /home/ilja/oracle/free/OKE/kubeconfig.private.local
DEFAULT_PUBLIC_KUBECONFIG := /home/ilja/oracle/free/OKE/kubeconfig.public
KUBECONFIG_PATH ?= $(if $(wildcard $(DEFAULT_PRIVATE_KUBECONFIG)),$(DEFAULT_PRIVATE_KUBECONFIG),$(DEFAULT_PUBLIC_KUBECONFIG))
IAM_NAMESPACE ?= iam-system
INGRESS_NAMESPACE ?= ingress-nginx
INGRESS_SERVICE ?= ingress-nginx-controller
EXTERNAL_DNS_NAMESPACE ?= external-dns
EXTERNALDNS_POLICY ?= sync
EXTERNALDNS_TXT_OWNER_ID ?= oracle-oke
REQUIRED_ENV_VARS := IAM_NAMESPACE INGRESS_CLASS_NAME CLUSTER_ISSUER_NAME ACME_EMAIL AUTH_DOMAIN TELEPORT_DOMAIN TELEPORT_KUBE_CLUSTER_NAME AUTHENTIK_POSTGRES_STORAGE_CLASS AUTHENTIK_POSTGRES_SIZE AUTHENTIK_REDIS_STORAGE_CLASS AUTHENTIK_REDIS_SIZE TELEPORT_STORAGE_CLASS TELEPORT_VOLUME_SIZE

HELM_ENV = HELM_REPOSITORY_CONFIG=$(HELM_DIR)/repositories.yaml HELM_REPOSITORY_CACHE=$(HELM_DIR)/cache HELM_CONFIG_HOME=$(HELM_DIR)/config HELM_CACHE_HOME=$(HELM_DIR)/helmcache HELM_DATA_HOME=$(HELM_DIR)/data
HELM = $(HELM_ENV) helm
HELM_KUBE = $(HELM) --kubeconfig $(KUBECONFIG_PATH)
KUBECTL = kubectl --kubeconfig $(KUBECONFIG_PATH)

.PHONY: check-env helm-dirs helm-repos render render-external-dns apply-namespaces apply-cert-manager apply-ingress-nginx apply-cluster-issuer apply-authentik-secret apply-authentik-redis apply-authentik apply-teleport apply-external-dns-secret apply-external-dns template-authentik template-teleport template-all cloudns-sync-iam-dns

check-env:
	@missing=0; \
	for var in $(REQUIRED_ENV_VARS); do \
		if [[ -z "$${!var-}" ]]; then \
			echo "Missing required variable: $$var"; \
			missing=1; \
		fi; \
	done; \
	if [[ "$${IAM_NAMESPACE-}" != "iam-system" ]]; then \
		echo "IAM_NAMESPACE must be fixed to iam-system, got '$${IAM_NAMESPACE-}'"; \
		missing=1; \
	fi; \
	if [[ $$missing -ne 0 ]]; then \
		exit 1; \
	fi

helm-dirs:
	mkdir -p $(HELM_DIR)/cache $(HELM_DIR)/config $(HELM_DIR)/helmcache $(HELM_DIR)/data $(RENDERED_DIR)

helm-repos: helm-dirs
	$(HELM) repo add jetstack https://charts.jetstack.io >/dev/null 2>&1 || true
	$(HELM) repo add ingress-nginx https://kubernetes.github.io/ingress-nginx >/dev/null 2>&1 || true
	$(HELM) repo add authentik https://charts.goauthentik.io >/dev/null 2>&1 || true
	$(HELM) repo add teleport https://charts.releases.teleport.dev >/dev/null 2>&1 || true
	$(HELM) repo add external-dns https://kubernetes-sigs.github.io/external-dns/ >/dev/null 2>&1 || true
	$(HELM) repo update >/dev/null

render: check-env helm-dirs
	envsubst '$${AUTH_DOMAIN} $${TELEPORT_DOMAIN}' < $(ROOT_DIR)/ingress-nginx/values.yaml.tmpl > $(RENDERED_DIR)/ingress-nginx.values.yaml
	envsubst < $(ROOT_DIR)/templates/cluster-issuer-http01.yaml.tmpl > $(RENDERED_DIR)/cluster-issuer-http01.yaml
	envsubst '$${IAM_NAMESPACE} $${AUTHENTIK_REDIS_STORAGE_CLASS} $${AUTHENTIK_REDIS_SIZE}' < $(ROOT_DIR)/manifests/authentik-redis.yaml.tmpl > $(RENDERED_DIR)/authentik-redis.yaml
	envsubst < $(ROOT_DIR)/manifests/teleport-ingress-passthrough.yaml.tmpl > $(RENDERED_DIR)/teleport-ingress-passthrough.yaml
	envsubst < $(ROOT_DIR)/authentik/values.yaml.tmpl > $(RENDERED_DIR)/authentik.values.yaml
	envsubst < $(ROOT_DIR)/teleport/values.yaml.tmpl > $(RENDERED_DIR)/teleport.values.yaml
	envsubst < $(ROOT_DIR)/teleport/teleport-data-pvc.yaml.tmpl > $(RENDERED_DIR)/teleport-data-pvc.yaml

render-external-dns: helm-dirs
	@test -n "$${CLOUDNS_ZONE-}" || (echo "CLOUDNS_ZONE is required"; exit 1)
	@test -n "$${EXTERNALDNS_TXT_OWNER_ID-}" || (echo "EXTERNALDNS_TXT_OWNER_ID is required"; exit 1)
	envsubst '$${CLOUDNS_ZONE} $${EXTERNALDNS_TXT_OWNER_ID} $${EXTERNALDNS_POLICY}' < $(ROOT_DIR)/external-dns/values.yaml.tmpl > $(RENDERED_DIR)/external-dns.values.yaml

apply-namespaces:
	$(KUBECTL) apply -f $(ROOT_DIR)/manifests/namespaces.yaml

apply-cert-manager: helm-repos
	$(HELM_KUBE) upgrade --install cert-manager jetstack/cert-manager \
		--namespace cert-manager \
		--create-namespace \
		--version $(CERT_MANAGER_CHART_VERSION) \
		--values $(ROOT_DIR)/cert-manager/values.yaml \
		--wait --timeout 10m

apply-ingress-nginx: helm-repos render
	$(HELM_KUBE) upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
		--namespace ingress-nginx \
		--create-namespace \
		--version $(INGRESS_NGINX_CHART_VERSION) \
		--values $(RENDERED_DIR)/ingress-nginx.values.yaml \
		--wait --timeout 10m

apply-cluster-issuer: render
	$(KUBECTL) apply -f $(RENDERED_DIR)/cluster-issuer-http01.yaml

apply-authentik-secret:
	test -f $(ROOT_DIR)/authentik/authentik-config.secret.yaml
	$(KUBECTL) apply -f $(ROOT_DIR)/authentik/authentik-config.secret.yaml

apply-authentik-redis: apply-authentik-secret render
	$(KUBECTL) apply -f $(RENDERED_DIR)/authentik-redis.yaml

apply-authentik: apply-authentik-secret helm-repos render
	$(HELM_KUBE) upgrade --install authentik authentik/authentik \
		--namespace $(IAM_NAMESPACE) \
		--create-namespace \
		--version $(AUTHENTIK_CHART_VERSION) \
		--values $(RENDERED_DIR)/authentik.values.yaml \
		--wait --timeout 15m

apply-teleport: helm-repos render
	$(KUBECTL) apply -f $(RENDERED_DIR)/teleport-data-pvc.yaml
	$(HELM_KUBE) upgrade --install teleport teleport/teleport-cluster \
		--namespace $(IAM_NAMESPACE) \
		--create-namespace \
		--version $(TELEPORT_CLUSTER_CHART_VERSION) \
		--values $(RENDERED_DIR)/teleport.values.yaml \
		--wait --timeout 15m
	$(KUBECTL) apply -f $(RENDERED_DIR)/teleport-ingress-passthrough.yaml

apply-external-dns-secret:
	$(KUBECTL) create namespace $(EXTERNAL_DNS_NAMESPACE) --dry-run=client -o yaml | $(KUBECTL) apply -f -
	test -f $(ROOT_DIR)/external-dns/cloudns-config.secret.yaml
	$(KUBECTL) apply -f $(ROOT_DIR)/external-dns/cloudns-config.secret.yaml

apply-external-dns: helm-repos render-external-dns apply-external-dns-secret
	$(HELM_KUBE) upgrade --install external-dns external-dns/external-dns \
		--namespace $(EXTERNAL_DNS_NAMESPACE) \
		--create-namespace \
		--version $(EXTERNAL_DNS_CHART_VERSION) \
		--values $(RENDERED_DIR)/external-dns.values.yaml \
		--wait --timeout 10m

template-authentik: helm-repos render
	@tmp_file="$$(mktemp)"; \
	$(HELM_KUBE) template authentik authentik/authentik \
		--namespace $(IAM_NAMESPACE) \
		--version $(AUTHENTIK_CHART_VERSION) \
		--values $(RENDERED_DIR)/authentik.values.yaml > "$$tmp_file"; \
	mv "$$tmp_file" $(RENDERED_DIR)/authentik.manifests.yaml

template-teleport: helm-repos render
	@tmp_file="$$(mktemp)"; \
	$(HELM_KUBE) template teleport teleport/teleport-cluster \
		--namespace $(IAM_NAMESPACE) \
		--version $(TELEPORT_CLUSTER_CHART_VERSION) \
		--values $(RENDERED_DIR)/teleport.values.yaml > "$$tmp_file"; \
	mv "$$tmp_file" $(RENDERED_DIR)/teleport.manifests.yaml

template-all: template-authentik template-teleport

cloudns-sync-iam-dns:
	@test -n "$${CLOUDNS_AUTH_ID-}" || (echo "CLOUDNS_AUTH_ID is required"; exit 1)
	@test -n "$${CLOUDNS_AUTH_PASSWORD-}" || (echo "CLOUDNS_AUTH_PASSWORD is required"; exit 1)
	@test -n "$${CLOUDNS_ZONE-}" || (echo "CLOUDNS_ZONE is required"; exit 1)
	@dns_ip="$$( $(KUBECTL) -n $(INGRESS_NAMESPACE) get svc $(INGRESS_SERVICE) -o jsonpath='{.status.loadBalancer.ingress[0].ip}' )"; \
	if [[ -z "$$dns_ip" ]]; then \
		if [[ -x /home/ilja/oracle/free/OKE/scripts/resolve-worker-host.sh ]]; then \
			dns_ip="$$(/home/ilja/oracle/free/OKE/scripts/resolve-worker-host.sh)"; \
		fi; \
	fi; \
	if [[ -z "$$dns_ip" ]]; then \
		echo "Unable to resolve DNS target IP from ingress LB or worker resolver"; \
		exit 1; \
	fi; \
	auth_suffix=".$${CLOUDNS_ZONE}"; \
	if [[ "$${AUTH_DOMAIN}" != *"$$auth_suffix" ]]; then \
		echo "AUTH_DOMAIN '$${AUTH_DOMAIN}' is not inside CLOUDNS_ZONE '$${CLOUDNS_ZONE}'"; \
		exit 1; \
	fi; \
	if [[ "$${TELEPORT_DOMAIN}" != *"$$auth_suffix" ]]; then \
		echo "TELEPORT_DOMAIN '$${TELEPORT_DOMAIN}' is not inside CLOUDNS_ZONE '$${CLOUDNS_ZONE}'"; \
		exit 1; \
	fi; \
	auth_host="$${AUTH_DOMAIN%$$auth_suffix}"; \
	teleport_host="$${TELEPORT_DOMAIN%$$auth_suffix}"; \
	echo "Syncing AUTH_DOMAIN and TELEPORT_DOMAIN A-records to $$dns_ip"; \
	CLOUDNS_HOST="$$auth_host" CLOUDNS_IPV4="$$dns_ip" bash "$(ROOT_DIR)/../scripts/cloudns_upsert_a.sh"; \
	CLOUDNS_HOST="$$teleport_host" CLOUDNS_IPV4="$$dns_ip" bash "$(ROOT_DIR)/../scripts/cloudns_upsert_a.sh"
