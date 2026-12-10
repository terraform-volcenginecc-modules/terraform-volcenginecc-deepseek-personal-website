locals {
  tags = [
    for key in sort(keys(var.common_tags)) : {
      key   = key
      value = var.common_tags[key]
    }
  ]

  site_ingress_permissions = [
    for index, cidr in var.site_access_cidrs : {
      cidr_ip         = cidr
      description     = "Open WebUI access"
      policy          = "accept"
      port_end        = var.application_port
      port_start      = var.application_port
      prefix_list_id  = ""
      priority        = 10 + index
      protocol        = "tcp"
      source_group_id = ""
    }
  ]

  # 固定开启 SSH，放行控制台私网来源，再合并用户额外来源并去重。
  ssh_ingress_permissions = [
    for index, cidr in distinct(concat(["100.64.0.0/10"], var.ssh_access_cidrs)) : {
      cidr_ip         = cidr
      description     = "Restricted SSH access"
      policy          = "accept"
      port_end        = 22
      port_start      = 22
      prefix_list_id  = ""
      priority        = 50 + index
      protocol        = "tcp"
      source_group_id = ""
    }
  ]
}

resource "volcenginecc_vpc_vpc" "main" {
  count = var.create_vpc ? 1 : 0

  cidr_block            = var.vpc_cidr
  description           = "Network for the DeepSeek personal site"
  enable_ipv_6          = false
  project_name          = var.project_name
  support_ipv_4_gateway = false
  vpc_name              = "${var.name_prefix}-vpc"
  tags                  = local.tags
}

resource "volcenginecc_vpc_subnet" "main" {
  count = var.create_vpc ? 1 : 0

  cidr_block  = var.subnet_cidr
  description = "Subnet for the DeepSeek personal site"
  subnet_name = "${var.name_prefix}-subnet"
  vpc_id      = volcenginecc_vpc_vpc.main[0].vpc_id
  zone_id     = var.zone_id
  tags        = local.tags
}

locals {
  vpc_id    = var.create_vpc ? volcenginecc_vpc_vpc.main[0].vpc_id : var.existing_vpc_id
  subnet_id = var.create_vpc ? volcenginecc_vpc_subnet.main[0].subnet_id : var.existing_subnet_id
}

resource "volcenginecc_vpc_security_group" "main" {
  # Serialize subnet and security-group operations in the same VPC.
  depends_on = [volcenginecc_vpc_subnet.main]

  # Validate reused network inputs before this resource consumes the VPC ID.
  lifecycle {
    precondition {
      condition     = var.create_vpc || var.existing_vpc_id != null
      error_message = "existing_vpc_id is required when create_vpc is false."
    }

    precondition {
      condition     = var.create_vpc || var.existing_subnet_id != null
      error_message = "existing_subnet_id is required when create_vpc is false."
    }
  }

  description         = "Restricted access for the DeepSeek personal site"
  project_name        = var.project_name
  security_group_name = "${var.name_prefix}-sg"
  vpc_id              = local.vpc_id

  ingress_permissions = concat(
    local.site_ingress_permissions,
    local.ssh_ingress_permissions
  )

  tags = local.tags
}
