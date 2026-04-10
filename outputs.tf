locals {
  instance_public_ip = try(aws_eip.openvpn[0].public_ip, aws_instance.openvpn.public_ip)
  access_server_host = var.access_server_acme_domain != "" ? var.access_server_acme_domain : local.instance_public_ip
}

output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.this.id
}

output "vpc_ipv6_cidr" {
  description = "VPC IPv6 CIDR"
  value       = aws_vpc.this.ipv6_cidr_block
}

output "public_subnet_id" {
  description = "Public subnet ID"
  value       = aws_subnet.public.id
}

output "public_subnet_ipv6_cidr" {
  description = "Public subnet IPv6 CIDR"
  value       = aws_subnet.public.ipv6_cidr_block
}

output "security_group_id" {
  description = "OpenVPN security group ID"
  value       = aws_security_group.openvpn.id
}

output "instance_id" {
  description = "OpenVPN EC2 instance ID"
  value       = aws_instance.openvpn.id
}

output "instance_public_ip" {
  description = "Public IPv4 for OpenVPN EC2 instance"
  value       = local.instance_public_ip
}

output "instance_public_dns" {
  description = "Public DNS for OpenVPN EC2 instance"
  value       = aws_instance.openvpn.public_dns
}

output "instance_ipv6" {
  description = "Primary IPv6 address of OpenVPN EC2 instance"
  value       = try(aws_instance.openvpn.ipv6_addresses[0], null)
}

output "openvpn_endpoint" {
  description = "OpenVPN Access Server UDP endpoint"
  value       = "udp://${local.instance_public_ip}:${var.access_server_udp_port}"
}

output "access_server_admin_url" {
  description = "OpenVPN Access Server admin UI URL"
  value       = "https://${local.access_server_host}:${var.access_server_admin_port}/admin"
}

output "access_server_client_url" {
  description = "OpenVPN Access Server client UI URL"
  value       = "https://${local.access_server_host}:${var.access_server_tcp_port}"
}

output "access_server_udp_endpoint" {
  description = "OpenVPN Access Server UDP endpoint"
  value       = "udp://${local.instance_public_ip}:${var.access_server_udp_port}"
}

output "ssh_command" {
  description = "SSH command for Ubuntu admin access"
  value       = "ssh -i ~/.ssh/id_rsa ubuntu@${local.instance_public_ip}"
}

output "cloudflare_dns_hostname" {
  description = "Cloudflare DNS hostname for the VPN endpoint (if enabled)."
  value       = try(cloudflare_record.vpn_a[0].hostname, try(cloudflare_record.vpn_aaaa[0].hostname, null))
}
