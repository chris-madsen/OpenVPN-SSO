variable "aws_region" {
  description = "AWS region where all resources are created."
  type        = string
  default     = "us-east-1"
}

variable "name_prefix" {
  description = "Prefix used in resource names and Name tags."
  type        = string
  default     = "openvpn-ee"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.50.0.0/16"
}

variable "public_subnet_cidr" {
  description = "CIDR block for the public subnet hosting the OpenVPN Access Server instance."
  type        = string
  default     = "10.50.1.0/24"
}

variable "availability_zone" {
  description = "Optional AZ override. If null, the first available AZ in the region is used."
  type        = string
  default     = null
}

variable "instance_type" {
  description = "EC2 instance type for OpenVPN Access Server."
  type        = string
  default     = "t4g.micro"
}

variable "cpu_architecture" {
  description = "CPU architecture for Ubuntu AMI lookup: x86_64 or arm64."
  type        = string
  default     = "arm64"

  validation {
    condition     = contains(["x86_64", "arm64"], var.cpu_architecture)
    error_message = "cpu_architecture must be either x86_64 or arm64."
  }
}

variable "ami_id" {
  description = "Optional explicit AMI ID. If null, latest Ubuntu 22.04 LTS AMI is discovered automatically."
  type        = string
  default     = null
}

variable "ssh_key_name" {
  description = "Optional EC2 Key Pair name. If null, <name_prefix>-ssh is used."
  type        = string
  default     = null
}

variable "ssh_public_key_path" {
  description = "Path to local SSH public key used to create EC2 Key Pair."
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}

variable "ssh_allowed_cidrs" {
  description = "IPv4 CIDRs allowed to reach SSH in Security Group. Keep broad if host firewall handles geo filtering."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "ssh_allowed_ipv6_cidrs" {
  description = "IPv6 CIDRs allowed to reach SSH in Security Group. Keep broad if host firewall handles geo filtering."
  type        = list(string)
  default     = ["::/0"]
}

variable "access_server_image" {
  description = "Container image for OpenVPN Access Server."
  type        = string
  default     = "docker.io/openvpn/openvpn-as:latest"
}

variable "access_server_udp_port" {
  description = "Host UDP port exposed for OpenVPN Access Server data channel (container 1194/udp)."
  type        = number
  default     = 1194
}

variable "access_server_tcp_port" {
  description = "Host TCP port exposed for OpenVPN Access Server client UI (container 443/tcp)."
  type        = number
  default     = 443
}

variable "access_server_admin_port" {
  description = "Host TCP port exposed for OpenVPN Access Server admin UI (container 943/tcp)."
  type        = number
  default     = 943
}

variable "access_server_data_dir" {
  description = "Persistent data directory for OpenVPN Access Server container state."
  type        = string
  default     = "/var/lib/openvpn-as"
}

variable "access_server_vpn_network6" {
  description = "IPv6 subnet used by Access Server for assigning VPN client addresses."
  type        = string
  default     = "fd42:4242:4242::/64"
}

variable "access_server_dns_servers" {
  description = "DNS servers configured on Access Server for VPN clients."
  type        = list(string)
  default     = ["1.1.1.1", "8.8.8.8", "2606:4700:4700::1111", "2001:4860:4860::8888"]
}

variable "access_server_enable_letsencrypt" {
  description = "Enable OpenVPN Access Server built-in ACME client to issue/renew a Let's Encrypt web certificate."
  type        = bool
  default     = true
}

variable "access_server_acme_profile" {
  description = "ACME cert profile for Access Server web certificate. Use shortlived for IP certificates."
  type        = string
  default     = "shortlived"
}

variable "access_server_acme_domain" {
  description = "Optional FQDN for Access Server ACME certificate (e.g. aws-openvpn-server.example.com). If set, DNS-based cert is requested instead of IP cert."
  type        = string
  default     = ""
}

variable "access_server_acme_alt_domain" {
  description = "Optional secondary FQDN added as SAN for Access Server ACME certificate to avoid exact-set LE rate-limit lockouts during rebuilds."
  type        = string
  default     = ""
}

variable "access_server_allowed_cidrs" {
  description = "Legacy fallback IPv4 CIDRs for Access Server ports when per-port CIDRs are not set."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "access_server_allowed_ipv6_cidrs" {
  description = "Legacy fallback IPv6 CIDRs for Access Server ports when per-port CIDRs are not set."
  type        = list(string)
  default     = ["::/0"]
}

variable "access_server_client_allowed_cidrs" {
  description = "IPv4 CIDRs allowed to reach Access Server client UI TCP port. If null, legacy access_server_allowed_cidrs is used."
  type        = list(string)
  default     = null
}

variable "access_server_client_allowed_ipv6_cidrs" {
  description = "IPv6 CIDRs allowed to reach Access Server client UI TCP port. If null, legacy access_server_allowed_ipv6_cidrs is used."
  type        = list(string)
  default     = null
}

variable "access_server_admin_allowed_cidrs" {
  description = "IPv4 CIDRs allowed to reach Access Server admin UI TCP port. If null, legacy access_server_allowed_cidrs is used."
  type        = list(string)
  default     = null
}

variable "access_server_admin_allowed_ipv6_cidrs" {
  description = "IPv6 CIDRs allowed to reach Access Server admin UI TCP port. If null, legacy access_server_allowed_ipv6_cidrs is used."
  type        = list(string)
  default     = null
}

variable "access_server_vpn_allowed_cidrs" {
  description = "IPv4 CIDRs allowed to reach Access Server VPN UDP port. If null, legacy access_server_allowed_cidrs is used."
  type        = list(string)
  default     = null
}

variable "access_server_vpn_allowed_ipv6_cidrs" {
  description = "IPv6 CIDRs allowed to reach Access Server VPN UDP port. If null, legacy access_server_allowed_ipv6_cidrs is used."
  type        = list(string)
  default     = null
}

variable "enforce_estonia_geo_filter" {
  description = "If true, host firewall allows SSH/OpenVPN Access Server only from Estonia public IP ranges (IPv4+IPv6), except ACME HTTPS challenge path."
  type        = bool
  default     = true
}

variable "access_server_enable_google_sso" {
  description = "If true, applies SAML settings for Google Workspace to Access Server via sacli."
  type        = bool
  default     = false
}

variable "access_server_saml_idp_entity_id" {
  description = "Google Workspace SAML IdP Entity ID."
  type        = string
  default     = ""
}

variable "access_server_saml_signon_endpoint" {
  description = "Google Workspace SAML Sign-On endpoint URL."
  type        = string
  default     = ""
}

variable "access_server_saml_idp_cert_pem" {
  description = "Google Workspace SAML X.509 certificate in PEM format."
  type        = string
  default     = ""
  sensitive   = true
}

variable "access_server_saml_metadata_url" {
  description = "Optional IdP metadata URL for automatic SAML bootstrap via sacli SamlConfigureFromMetadata."
  type        = string
  default     = ""
}

variable "access_server_saml_sp_hostname" {
  description = "Optional SAML SP hostname override for Access Server."
  type        = string
  default     = ""
}

variable "allocate_eip" {
  description = "Whether to allocate and attach an Elastic IP to the instance."
  type        = bool
  default     = true
}

variable "root_volume_size" {
  description = "Root volume size in GiB."
  type        = number
  default     = 16
}

variable "vpn_access_slice_cpu_quota" {
  description = "CPU quota for OpenVPN Access Server service slice."
  type        = string
  default     = "120%"
}

variable "vpn_access_slice_memory_max" {
  description = "Memory limit for OpenVPN Access Server service slice."
  type        = string
  default     = "512M"
}

variable "vpn_access_slice_tasks_max" {
  description = "Task limit for OpenVPN Access Server service slice."
  type        = number
  default     = 512
}

variable "tags" {
  description = "Extra tags to apply to all resources."
  type        = map(string)
  default     = {}
}

variable "cloudflare_enabled" {
  description = "If true, manage Cloudflare DNS records for the VPN hostname."
  type        = bool
  default     = false
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token with Zone DNS edit permissions. Prefer setting via TF_VAR_cloudflare_api_token."
  type        = string
  default     = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  sensitive   = true
}

variable "cloudflare_zone_id" {
  description = "Cloudflare Zone ID where VPN DNS records are created."
  type        = string
  default     = ""
}

variable "cloudflare_record_name" {
  description = "DNS record name in the Cloudflare zone (e.g. vpn or aws-openvpn-server)."
  type        = string
  default     = ""
}

variable "cloudflare_proxied" {
  description = "Whether Cloudflare proxy should be enabled for the record. Keep false for VPN."
  type        = bool
  default     = false
}

variable "cloudflare_ttl" {
  description = "TTL for Cloudflare records (ignored when cloudflare_proxied=true)."
  type        = number
  default     = 300

  validation {
    condition     = var.cloudflare_ttl == 1 || (var.cloudflare_ttl >= 60 && var.cloudflare_ttl <= 86400)
    error_message = "cloudflare_ttl must be 1 (auto) or between 60 and 86400."
  }
}

variable "cloudflare_manage_aaaa" {
  description = "If true, create an AAAA record pointing to instance IPv6."
  type        = bool
  default     = true
}
