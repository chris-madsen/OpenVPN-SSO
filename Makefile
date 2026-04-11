.PHONY: vpn-connect vpn-disconnect vpn-client-url oracle-iam-deploy oracle-authentik-bootstrap oracle-teleport-oidc oracle-teleport-node-token aws-teleport-node-deploy oracle-oci-security-apply cloudns-sync-openvpn-dns

OVPN_CONFIG ?= $(HOME)/Downloads/profile-userlocked.ovpn
OVPN_PID_FILE ?= /tmp/openvpn-client.pid
OVPN_LOG_FILE ?= /tmp/openvpn-client.log
VPN_WAIT_SECONDS ?= 20
VPN_DNS_SERVERS ?= 1.1.1.1 8.8.8.8 2606:4700:4700::1111 2001:4860:4860::8888
IAM_ENV_FILE ?= /media/ilja/DATA/algo/openVPN/oracle/iam/.env
CLOUDNS_HOST ?= @
CLOUDNS_TTL ?= 60
OVPN3 ?= openvpn3
OVPN_OPEN_BROWSER ?= 0

vpn-client-url:
	@cd /media/ilja/DATA/algo/openVPN && tofu output -raw access_server_client_url

oracle-iam-deploy:
	@cd /media/ilja/DATA/algo/openVPN && bash scripts/oracle_iam_nixos_apply.sh "$(IAM_ENV_FILE)"

oracle-authentik-bootstrap:
	@cd /media/ilja/DATA/algo/openVPN && bash scripts/oracle_authentik_bootstrap.sh "$(IAM_ENV_FILE)"

oracle-teleport-oidc:
	@cd /media/ilja/DATA/algo/openVPN && bash scripts/oracle_teleport_apply_oidc.sh "$(IAM_ENV_FILE)"

oracle-teleport-node-token:
	@cd /media/ilja/DATA/algo/openVPN && bash scripts/oracle_teleport_issue_node_token.sh "$(IAM_ENV_FILE)"

aws-teleport-node-deploy:
	@cd /media/ilja/DATA/algo/openVPN && bash scripts/aws_teleport_node_deploy.sh "$(IAM_ENV_FILE)"

oracle-oci-security-apply:
	@cd /media/ilja/DATA/algo/openVPN && bash scripts/oracle_oci_security_apply.sh

cloudns-sync-openvpn-dns:
	@test -n "$$CLOUDNS_AUTH_ID" || (echo "CLOUDNS_AUTH_ID is required"; exit 1)
	@test -n "$$CLOUDNS_AUTH_PASSWORD" || (echo "CLOUDNS_AUTH_PASSWORD is required"; exit 1)
	@test -n "$$CLOUDNS_ZONE" || (echo "CLOUDNS_ZONE is required"; exit 1)
	@cd /media/ilja/DATA/algo/openVPN && \
	CLOUDNS_HOST="$(CLOUDNS_HOST)" \
	CLOUDNS_TTL="$(CLOUDNS_TTL)" \
	CLOUDNS_IPV4="$$(tofu output -raw instance_public_ip)" \
	CLOUDNS_IPV6="$$(tofu output -raw instance_ipv6)" \
	bash scripts/cloudns_upsert_a.sh

vpn-connect:
	@set -eu; \
	cfg="$(OVPN_CONFIG)"; \
	test -f "$$cfg" || { \
		echo "OpenVPN config not found: $(OVPN_CONFIG)"; \
		echo "Download profile from: $$(cd /media/ilja/DATA/algo/openVPN && tofu output -raw access_server_client_url)"; \
		exit 1; \
	}; \
	if grep -q "OVPN_ACCESS_SERVER_AUTOLOGIN=1" "$$cfg"; then \
		echo "Autologin profile is no longer accepted by this Access Server."; \
		echo "Use a user-locked profile from the client portal."; \
		echo "Example: make vpn-connect OVPN_CONFIG=$(HOME)/Downloads/profile-userlocked.ovpn"; \
		exit 2; \
	fi; \
	use_ovpn3=0; \
	if grep -qi "auth pending method (WEB_AUTH)" "$$cfg"; then \
		use_ovpn3=1; \
	fi; \
	if grep -qE '^setenv[[:space:]]+CLIENT_CERT[[:space:]]+0' "$$cfg" && \
	   grep -qE '^auth-user-pass([[:space:]].*)?$$' "$$cfg"; then \
		use_ovpn3=1; \
	fi; \
		if [ "$$use_ovpn3" = "1" ]; then \
			if ! command -v "$(OVPN3)" >/dev/null 2>&1; then \
				echo "This profile requires WEB_AUTH (SAML). Install openvpn3 client."; \
				exit 1; \
			fi; \
			cfg_base="$$(basename "$$cfg")"; \
		session_path="$$("$(OVPN3)" sessions-list 2>/dev/null | awk -v cfg="$$cfg" -v base="$$cfg_base" ' \
			$$1=="Path:" {path=$$2; is_match=0} \
			$$1=="Config" && $$2=="name:" { \
				line=$$0; \
				sub(/^[[:space:]]*Config name:[[:space:]]*/, "", line); \
				sub(/[[:space:]]+\\(Config not available\\).*/, "", line); \
				gsub(/^[[:space:]]+|[[:space:]]+$$/, "", line); \
				if (line == cfg || line == base || index(line, cfg) > 0 || index(line, base) > 0) is_match=1; \
			} \
			$$1=="Status:" && is_match {print path; exit} \
		')"; \
			if [ -z "$$session_path" ]; then \
				start_out="$$("$(OVPN3)" session-start --config "$$cfg" --background 2>&1 || true)"; \
				echo "$$start_out"; \
				session_path="$$(printf '%s\n' "$$start_out" | sed -n 's/^Session path:[[:space:]]*//p' | tail -n1)"; \
				if [ -z "$$session_path" ]; then \
					echo "Failed to start openvpn3 session for $$cfg"; \
					exit 1; \
				fi; \
			fi; \
		auth_url=""; \
		for _ in $$(seq 1 12); do \
			status_line="$$("$(OVPN3)" sessions-list 2>/dev/null | awk -v path="$$session_path" ' \
				$$1=="Path:" {inblk=($$2==path)} \
				inblk && $$1=="Status:" { \
					line=$$0; \
					sub(/^[[:space:]]*Status:[[:space:]]*/, "", line); \
					print line; \
					exit; \
				} \
			')"; \
			if printf '%s\n' "$$status_line" | grep -q "Client connected"; then \
				echo "VPN connected via openvpn3. session=$$session_path"; \
				exit 0; \
			fi; \
			auth_out="$$("$(OVPN3)" session-auth 2>/dev/null || true)"; \
			auth_url="$$(printf '%s\n' "$$auth_out" | awk -v path="$$session_path" ' \
				$$1=="Path:" {inblk=($$2==path)} \
				inblk && $$1=="Auth" && $$2=="URL:" { \
					line=$$0; \
					sub(/^[[:space:]]*Auth URL:[[:space:]]*/, "", line); \
					print line; \
					exit; \
				} \
			')"; \
			if [ -n "$$auth_url" ]; then \
				break; \
			fi; \
			sleep 1; \
		done; \
		if [ -n "$$auth_url" ]; then \
			echo "Open this URL to finish SSO:"; \
			echo "$$auth_url"; \
			if [ "$(OVPN_OPEN_BROWSER)" = "1" ]; then \
				command -v xdg-open >/dev/null 2>&1 && xdg-open "$$auth_url" >/dev/null 2>&1 || true; \
			fi; \
		fi; \
		echo "Session is waiting for web authentication. Re-run 'make vpn-connect' after SSO."; \
		else \
			sudo killall openvpn 2>/dev/null || true; \
		sudo rm -f "$(OVPN_PID_FILE)" "$(OVPN_LOG_FILE)"; \
		cfg_dir="$$(dirname "$(OVPN_CONFIG)")"; \
		sudo openvpn --cd "$$cfg_dir" --config "$(OVPN_CONFIG)" --daemon --writepid "$(OVPN_PID_FILE)" --log "$(OVPN_LOG_FILE)"; \
		for i in $$(seq 1 "$(VPN_WAIT_SECONDS)"); do \
			if sudo grep -q "Initialization Sequence Completed" "$(OVPN_LOG_FILE)"; then \
				break; \
			fi; \
			sleep 1; \
		done; \
		if ! sudo grep -q "Initialization Sequence Completed" "$(OVPN_LOG_FILE)"; then \
			echo "VPN did not connect in $(VPN_WAIT_SECONDS)s. Recent log:"; \
			sudo tail -n 60 "$(OVPN_LOG_FILE)" || true; \
			exit 1; \
		fi; \
		tun_if="$$(sudo awk '/TUN\\/TAP device/ {print $$4}' "$(OVPN_LOG_FILE)" | tail -n1)"; \
		[ -n "$$tun_if" ] || tun_if="tun0"; \
		route_ready=0; \
		for i in $$(seq 1 "$(VPN_WAIT_SECONDS)"); do \
			if ip route show | grep -qE "^(0\\.0\\.0\\.0/1|128\\.0\\.0\\.0/1) .* dev $$tun_if" && \
			   ip -6 route show | grep -Eq "^(::/1|2000::/4|3000::/4|8000::/1) dev $$tun_if"; then \
				route_ready=1; \
				break; \
			fi; \
			sleep 1; \
		done; \
		if [ "$$route_ready" != "1" ]; then \
			echo "VPN control channel is up, but full-tunnel routes were not applied in time."; \
			echo "Check Access Server route-push settings and client profile."; \
			sudo tail -n 80 "$(OVPN_LOG_FILE)" || true; \
			exit 1; \
		fi; \
		sudo resolvectl dns "$$tun_if" $(VPN_DNS_SERVERS) >/dev/null 2>&1 || true; \
		sudo resolvectl domain "$$tun_if" "~." >/dev/null 2>&1 || true; \
		sudo resolvectl default-route "$$tun_if" yes >/dev/null 2>&1 || true; \
		pid="$$(sudo cat "$(OVPN_PID_FILE)" 2>/dev/null || true)"; \
		echo "VPN connected. iface=$$tun_if pid=$$pid log=$(OVPN_LOG_FILE)"; \
	fi

vpn-disconnect:
	@set -eu; \
	cfg="$(OVPN_CONFIG)"; \
	use_ovpn3=0; \
	if grep -qi "auth pending method (WEB_AUTH)" "$$cfg"; then \
		use_ovpn3=1; \
	fi; \
	if grep -qE '^setenv[[:space:]]+CLIENT_CERT[[:space:]]+0' "$$cfg" && \
	   grep -qE '^auth-user-pass([[:space:]].*)?$$' "$$cfg"; then \
		use_ovpn3=1; \
	fi; \
	if [ "$$use_ovpn3" = "1" ] && command -v "$(OVPN3)" >/dev/null 2>&1; then \
		cfg_base="$$(basename "$$cfg")"; \
		paths="$$("$(OVPN3)" sessions-list 2>/dev/null | awk -v cfg="$$cfg" -v base="$$cfg_base" ' \
			$$1=="Path:" {path=$$2; is_match=0} \
			$$1=="Config" && $$2=="name:" { \
				line=$$0; \
				sub(/^[[:space:]]*Config name:[[:space:]]*/, "", line); \
				sub(/[[:space:]]+\\(Config not available\\).*/, "", line); \
				gsub(/^[[:space:]]+|[[:space:]]+$$/, "", line); \
				if (line == cfg || line == base || index(line, cfg) > 0 || index(line, base) > 0) is_match=1; \
			} \
			$$1=="Status:" && is_match {print path; is_match=0} \
		')"; \
		if [ -z "$$paths" ]; then \
			paths="$$("$(OVPN3)" sessions-list 2>/dev/null | awk ' \
				$$1=="Path:" {path=$$2} \
				$$1=="Status:" {print path} \
			')"; \
		fi; \
		if [ -n "$$paths" ]; then \
			printf '%s\n' "$$paths" | sort -u | while IFS= read -r p; do \
				[ -n "$$p" ] || continue; \
				"$(OVPN3)" session-manage --path "$$p" --disconnect >/dev/null 2>&1 || true; \
			done; \
			echo "VPN disconnected (openvpn3)."; \
		else \
			echo "No openvpn3 sessions found."; \
		fi; \
		"$(OVPN3)" session-manage --cleanup >/dev/null 2>&1 || true; \
		# openvpn3 may occasionally leave orphan service-client workers after disconnect.; \
		# they keep ghost connections server-side and consume license slots.; \
		workers="$$(ps -eo pid=,args= | awk '$$2 ~ /openvpn3-service-client$$/ {print $$1}')"; \
		if [ -n "$$workers" ]; then echo "$$workers" | xargs -r sudo kill -9 >/dev/null 2>&1 || true; fi; \
		# If no openvpn3 sessions remain, remove stale tunnel links/routes left by orphan workers.; \
		if ! "$(OVPN3)" sessions-list 2>/dev/null | awk '$$1=="Path:" {found=1} END{exit found?0:1}'; then \
			for tun_if in $$(ip -o link show | awk -F': ' '$$2 ~ /^tun[0-9]+$$/ {print $$2}'); do \
				sudo ip route del 0.0.0.0/1 dev "$$tun_if" 2>/dev/null || true; \
				sudo ip route del 128.0.0.0/1 dev "$$tun_if" 2>/dev/null || true; \
				sudo ip -6 route del ::/1 dev "$$tun_if" 2>/dev/null || true; \
				sudo ip -6 route del 8000::/1 dev "$$tun_if" 2>/dev/null || true; \
				sudo ip -6 route del 2000::/4 dev "$$tun_if" 2>/dev/null || true; \
				sudo ip -6 route del 3000::/4 dev "$$tun_if" 2>/dev/null || true; \
				sudo ip link set "$$tun_if" down 2>/dev/null || true; \
				sudo ip tuntap del dev "$$tun_if" mode tun 2>/dev/null || true; \
			done; \
			# Also clear endpoint host-routes derived from this profile's remote hosts.; \
			default_line="$$(ip route show default 2>/dev/null | head -n1 || true)"; \
			default_gw="$$(printf '%s\n' "$$default_line" | awk '{for(i=1;i<=NF;i++) if($$i=="via") {print $$(i+1); exit}}')"; \
			default_dev="$$(printf '%s\n' "$$default_line" | awk '{for(i=1;i<=NF;i++) if($$i=="dev") {print $$(i+1); exit}}')"; \
			rem_hosts="$$(awk '$$1=="remote" && NF>=2 {print $$2}' "$$cfg" | sort -u)"; \
			for h in $$rem_hosts; do \
				ips="$$h"; \
				if ! printf '%s\n' "$$h" | grep -Eq '^[0-9]+(\\.[0-9]+){3}$$'; then \
					ips="$$(getent ahostsv4 "$$h" | awk '{print $$1}' | sort -u)"; \
				fi; \
				for rip in $$ips; do \
					[ -n "$$rip" ] || continue; \
					if [ -n "$$default_gw" ] && [ -n "$$default_dev" ]; then \
						sudo ip route del "$$rip" via "$$default_gw" dev "$$default_dev" 2>/dev/null || true; \
					else \
						sudo ip route del "$$rip" 2>/dev/null || true; \
					fi; \
				done; \
			done; \
		fi; \
		exit 0; \
	fi; \
	pid_file="$(OVPN_PID_FILE)"; \
	killed="0"; \
	if sudo test -s "$$pid_file"; then \
		pid="$$(sudo cat "$$pid_file" 2>/dev/null || true)"; \
		if [ -n "$$pid" ] && sudo kill -0 "$$pid" 2>/dev/null; then \
			sudo kill "$$pid" 2>/dev/null || true; \
			killed="1"; \
		fi; \
	fi; \
	pids="$$(ps -eo pid=,args= | awk -v cfg="$$cfg" '$$0 ~ /[[:space:]]openvpn([[:space:]]|$$)/ && index($$0, "--config " cfg) { print $$1 }')"; \
	if [ -n "$$pids" ]; then \
		echo "$$pids" | xargs -r sudo kill 2>/dev/null || true; \
		killed="1"; \
	fi; \
	for i in $$(seq 1 8); do \
		left="$$(ps -eo pid=,args= | awk -v cfg="$$cfg" '$$0 ~ /[[:space:]]openvpn([[:space:]]|$$)/ && index($$0, "--config " cfg) { print $$1 }')"; \
		[ -z "$$left" ] && break; \
		sleep 1; \
	done; \
	left="$$(ps -eo pid=,args= | awk -v cfg="$$cfg" '$$0 ~ /[[:space:]]openvpn([[:space:]]|$$)/ && index($$0, "--config " cfg) { print $$1 }')"; \
	if [ -n "$$left" ]; then \
		echo "$$left" | xargs -r sudo kill -9 2>/dev/null || true; \
		killed="1"; \
	fi; \
	sudo rm -f "$$pid_file"; \
	for tun_if in $$(ip -o link show | awk -F': ' '$$2 ~ /^tun[0-9]+$$/ {print $$2}'); do \
		sudo resolvectl revert "$$tun_if" >/dev/null 2>&1 || true; \
	done; \
	if ip route show | grep -qE '^(0\.0\.0\.0/1|128\.0\.0\.0/1) .* dev tun0' || ip -6 route show | grep -qE '^(::/3|2000::/4|3000::/4) dev tun0'; then \
		sudo ip route del 0.0.0.0/1 dev tun0 2>/dev/null || true; \
		sudo ip route del 128.0.0.0/1 dev tun0 2>/dev/null || true; \
		sudo ip -6 route del ::/3 dev tun0 2>/dev/null || true; \
		sudo ip -6 route del 2000::/4 dev tun0 2>/dev/null || true; \
		sudo ip -6 route del 3000::/4 dev tun0 2>/dev/null || true; \
	fi; \
	for tun_if in $$(ip -o link show | awk -F': ' '$$2 ~ /^tun[0-9]+$$/ {print $$2}'); do \
		sudo ip link set "$$tun_if" down 2>/dev/null || true; \
		sudo ip tuntap del dev "$$tun_if" mode tun 2>/dev/null || true; \
	done; \
	if [ "$$killed" = "1" ]; then \
		echo "VPN disconnected."; \
	else \
		echo "No matching OpenVPN client process found for config: $$cfg"; \
	fi
