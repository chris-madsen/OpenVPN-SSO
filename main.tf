data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  az_name = coalesce(var.availability_zone, data.aws_availability_zones.available.names[0])

  ubuntu_arch_suffix = var.cpu_architecture == "arm64" ? "arm64" : "amd64"

  ssh_key_name = coalesce(var.ssh_key_name, "${var.name_prefix}-ssh")

  common_tags = merge(var.tags, {
    Project = var.name_prefix
  })

  cloudflare_dns_enabled = var.cloudflare_enabled && var.cloudflare_zone_id != "" && var.cloudflare_record_name != ""
  cloudflare_record_ttl  = var.cloudflare_proxied ? 1 : var.cloudflare_ttl

  access_server_client_allowed_cidrs      = var.access_server_client_allowed_cidrs != null ? var.access_server_client_allowed_cidrs : var.access_server_allowed_cidrs
  access_server_client_allowed_ipv6_cidrs = var.access_server_client_allowed_ipv6_cidrs != null ? var.access_server_client_allowed_ipv6_cidrs : var.access_server_allowed_ipv6_cidrs
  access_server_admin_allowed_cidrs       = var.access_server_admin_allowed_cidrs != null ? var.access_server_admin_allowed_cidrs : var.access_server_allowed_cidrs
  access_server_admin_allowed_ipv6_cidrs  = var.access_server_admin_allowed_ipv6_cidrs != null ? var.access_server_admin_allowed_ipv6_cidrs : var.access_server_allowed_ipv6_cidrs
  access_server_vpn_allowed_cidrs         = var.access_server_vpn_allowed_cidrs != null ? var.access_server_vpn_allowed_cidrs : var.access_server_allowed_cidrs
  access_server_vpn_allowed_ipv6_cidrs    = var.access_server_vpn_allowed_ipv6_cidrs != null ? var.access_server_vpn_allowed_ipv6_cidrs : var.access_server_allowed_ipv6_cidrs
}

data "aws_ami" "ubuntu" {
  count       = var.ami_id == null ? 1 : 0
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-${local.ubuntu_arch_suffix}-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_vpc" "this" {
  cidr_block                       = var.vpc_cidr
  enable_dns_hostnames             = true
  enable_dns_support               = true
  assign_generated_ipv6_cidr_block = true

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-vpc"
  })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-igw"
  })
}

resource "aws_subnet" "public" {
  vpc_id                          = aws_vpc.this.id
  cidr_block                      = var.public_subnet_cidr
  availability_zone               = local.az_name
  map_public_ip_on_launch         = true
  assign_ipv6_address_on_creation = true
  ipv6_cidr_block                 = cidrsubnet(aws_vpc.this.ipv6_cidr_block, 8, 0)

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-public-subnet"
  })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  route {
    ipv6_cidr_block = "::/0"
    gateway_id      = aws_internet_gateway.this.id
  }

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-public-rt"
  })
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "openvpn" {
  name        = "${var.name_prefix}-sg"
  description = "OpenVPN Access Server and SSH access"
  vpc_id      = aws_vpc.this.id

  dynamic "ingress" {
    for_each = var.ssh_allowed_cidrs
    content {
      description = "SSH IPv4"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = var.ssh_allowed_ipv6_cidrs
    content {
      description      = "SSH IPv6"
      from_port        = 22
      to_port          = 22
      protocol         = "tcp"
      ipv6_cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = local.access_server_vpn_allowed_cidrs
    content {
      description = "Access Server VPN UDP IPv4"
      from_port   = var.access_server_udp_port
      to_port     = var.access_server_udp_port
      protocol    = "udp"
      cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = local.access_server_client_allowed_cidrs
    content {
      description = "Access Server Client UI IPv4"
      from_port   = var.access_server_tcp_port
      to_port     = var.access_server_tcp_port
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = local.access_server_admin_allowed_cidrs
    content {
      description = "Access Server Admin UI IPv4"
      from_port   = var.access_server_admin_port
      to_port     = var.access_server_admin_port
      protocol    = "tcp"
      cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = local.access_server_vpn_allowed_ipv6_cidrs
    content {
      description      = "Access Server VPN UDP IPv6"
      from_port        = var.access_server_udp_port
      to_port          = var.access_server_udp_port
      protocol         = "udp"
      ipv6_cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = local.access_server_client_allowed_ipv6_cidrs
    content {
      description      = "Access Server Client UI IPv6"
      from_port        = var.access_server_tcp_port
      to_port          = var.access_server_tcp_port
      protocol         = "tcp"
      ipv6_cidr_blocks = [ingress.value]
    }
  }

  dynamic "ingress" {
    for_each = local.access_server_admin_allowed_ipv6_cidrs
    content {
      description      = "Access Server Admin UI IPv6"
      from_port        = var.access_server_admin_port
      to_port          = var.access_server_admin_port
      protocol         = "tcp"
      ipv6_cidr_blocks = [ingress.value]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port        = 0
    to_port          = 0
    protocol         = "-1"
    ipv6_cidr_blocks = ["::/0"]
  }

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-sg"
  })
}

resource "aws_key_pair" "this" {
  key_name   = local.ssh_key_name
  public_key = trimspace(file(pathexpand(var.ssh_public_key_path)))

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-ssh-key"
  })
}

resource "aws_instance" "openvpn" {
  ami                    = var.ami_id != null ? var.ami_id : data.aws_ami.ubuntu[0].id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.openvpn.id]
  key_name               = aws_key_pair.this.key_name
  source_dest_check      = false
  ipv6_address_count     = 1

  user_data_base64 = base64gzip(templatefile("${path.module}/templates/openvpn-user-data.sh.tftpl", {
    enforce_estonia_geo_filter    = var.enforce_estonia_geo_filter
    nix_flake                     = file("${path.module}/nix/flake.nix")
    access_server_image           = var.access_server_image
    access_server_udp_port        = var.access_server_udp_port
    access_server_tcp_port        = var.access_server_tcp_port
    access_server_admin_port      = var.access_server_admin_port
    access_server_data_dir        = var.access_server_data_dir
    access_server_vpn_network6    = var.access_server_vpn_network6
    access_server_dns_servers     = var.access_server_dns_servers
    access_server_letsencrypt     = var.access_server_enable_letsencrypt
    access_server_acme_profile    = var.access_server_acme_profile
    access_server_acme_domain     = var.access_server_acme_domain
    access_server_acme_alt_domain = var.access_server_acme_alt_domain
    access_server_google_sso      = var.access_server_enable_google_sso
    access_server_saml_entity     = var.access_server_saml_idp_entity_id
    access_server_saml_signon     = var.access_server_saml_signon_endpoint
    access_server_saml_cert       = var.access_server_saml_idp_cert_pem
    access_server_saml_metaurl    = var.access_server_saml_metadata_url
    access_server_saml_host       = var.access_server_saml_sp_hostname
    vpn_access_cpu_quota          = var.vpn_access_slice_cpu_quota
    vpn_access_memory_max         = var.vpn_access_slice_memory_max
    vpn_access_tasks_max          = var.vpn_access_slice_tasks_max
  }))

  user_data_replace_on_change = true

  root_block_device {
    volume_size = var.root_volume_size
    volume_type = "gp3"
    encrypted   = true
  }

  metadata_options {
    http_tokens = "required"
  }

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-ec2"
  })
}

resource "aws_eip" "openvpn" {
  count    = var.allocate_eip ? 1 : 0
  instance = aws_instance.openvpn.id
  domain   = "vpc"

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-eip"
  })
}

resource "cloudflare_record" "vpn_a" {
  count   = local.cloudflare_dns_enabled ? 1 : 0
  zone_id = var.cloudflare_zone_id
  name    = var.cloudflare_record_name
  type    = "A"
  value   = try(aws_eip.openvpn[0].public_ip, aws_instance.openvpn.public_ip)
  ttl     = local.cloudflare_record_ttl
  proxied = var.cloudflare_proxied
}

resource "cloudflare_record" "vpn_aaaa" {
  count = local.cloudflare_dns_enabled && var.cloudflare_manage_aaaa && try(aws_instance.openvpn.ipv6_addresses[0], null) != null ? 1 : 0

  zone_id = var.cloudflare_zone_id
  name    = var.cloudflare_record_name
  type    = "AAAA"
  value   = aws_instance.openvpn.ipv6_addresses[0]
  ttl     = local.cloudflare_record_ttl
  proxied = var.cloudflare_proxied
}
