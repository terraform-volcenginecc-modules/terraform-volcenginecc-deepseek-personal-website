variable "region" {
  description = "Volcengine region in which resources are managed."
  type        = string

  validation {
    condition     = length(trimspace(var.region)) > 0
    error_message = "region must not be empty."
  }
}

variable "zone_id" {
  description = "Availability zone used by the subnet and ECS instance."
  type        = string

  validation {
    condition     = length(trimspace(var.zone_id)) > 0
    error_message = "zone_id must not be empty."
  }
}

variable "name_prefix" {
  description = "Prefix used for resource names."
  type        = string
  default     = "deepseek-site"

  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9_.-]{1,62}$", var.name_prefix))
    error_message = "name_prefix must start with a letter and contain 2-63 letters, digits, dots, underscores, or hyphens."
  }
}

variable "project_name" {
  description = "Volcengine project name assigned to supported resources."
  type        = string
  default     = "default"
}

variable "create_vpc" {
  description = "Whether to create a dedicated VPC and subnet."
  type        = bool
  default     = true
}

variable "existing_vpc_id" {
  description = "Existing VPC ID. Required when create_vpc is false."
  type        = string
  default     = null

  validation {
    condition     = var.existing_vpc_id == null ? true : length(trimspace(var.existing_vpc_id)) > 0
    error_message = "existing_vpc_id must be null or a non-empty VPC ID."
  }
}

variable "existing_subnet_id" {
  description = "Existing subnet ID. Required when create_vpc is false."
  type        = string
  default     = null

  validation {
    condition     = var.existing_subnet_id == null ? true : length(trimspace(var.existing_subnet_id)) > 0
    error_message = "existing_subnet_id must be null or a non-empty subnet ID."
  }
}

variable "vpc_cidr" {
  description = "IPv4 CIDR of the new VPC."
  type        = string
  default     = "192.168.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR."
  }
}

variable "subnet_cidr" {
  description = "IPv4 CIDR of the new subnet."
  type        = string
  default     = "192.168.1.0/24"

  validation {
    condition     = can(cidrnetmask(var.subnet_cidr))
    error_message = "subnet_cidr must be a valid IPv4 CIDR."
  }
}

variable "site_access_cidrs" {
  description = "IPv4 CIDRs allowed to access Open WebUI on application_port. Use an administrator /32 during bootstrap."
  type        = list(string)

  validation {
    condition = (
      length(var.site_access_cidrs) > 0 &&
      length(var.site_access_cidrs) <= 20 &&
      alltrue([for cidr in var.site_access_cidrs : can(cidrnetmask(cidr))])
    )
    error_message = "site_access_cidrs must contain 1-20 valid IPv4 CIDRs."
  }
}

variable "network_destroy_wait_seconds" {
  description = "Seconds to wait after ECS deletion before deleting its security group and network, allowing asynchronous ENI release."
  type        = number
  default     = 120
  nullable    = false

  validation {
    condition     = var.network_destroy_wait_seconds >= 0 && floor(var.network_destroy_wait_seconds) == var.network_destroy_wait_seconds
    error_message = "network_destroy_wait_seconds must be a non-negative integer."
  }
}

variable "enable_ssh" {
  description = "Whether to allow SSH access. Cloud Assistant remains available when this is false."
  type        = bool
  default     = false
}

variable "ssh_access_cidrs" {
  description = "IPv4 CIDRs allowed to access SSH when enable_ssh is true."
  type        = list(string)
  default     = []

  validation {
    condition = (
      length(var.ssh_access_cidrs) <= 20 &&
      alltrue([for cidr in var.ssh_access_cidrs : can(cidrnetmask(cidr))])
    )
    error_message = "ssh_access_cidrs must contain at most 20 valid IPv4 CIDRs."
  }
}

variable "ecs_login_method" {
  description = "ECS login credential: key_pair or password. Linux uses only the key pair if both credentials are sent."
  type        = string
  default     = "key_pair"
  nullable    = false

  validation {
    condition     = contains(["key_pair", "password"], var.ecs_login_method)
    error_message = "ecs_login_method must be key_pair or password."
  }
}

variable "ecs_password" {
  description = "Initial ECS root password for password login. Keep published terraform.tfvars password placeholders empty; fill locally or remove the assignment before using TF_VAR_ecs_password. Sensitive values still enter Terraform Plan/State."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition = var.ecs_password == null ? true : (
      length(var.ecs_password) >= 8 &&
      length(var.ecs_password) <= 30 &&
      can(regex("^[A-Za-z0-9`~!@#$%^&*()_+=|{}:;'<>,.?/\\[\\]-]+$", var.ecs_password)) &&
      length([for pattern in ["[A-Z]", "[a-z]", "[0-9]", "[^A-Za-z0-9]"] : pattern if can(regex(pattern, var.ecs_password))]) >= 3 &&
      !startswith(var.ecs_password, "/") &&
      !startswith(var.ecs_password, "$6$")
    )
    error_message = "ecs_password must be 8-30 allowed ASCII characters, include at least three of uppercase/lowercase/digits/special characters, and not start with / or $6$."
  }
}

variable "key_pair_name" {
  description = "Existing ECS key pair name. Required when enable_ssh is true and ecs_login_method is key_pair; not sent in password mode."
  type        = string
  default     = null

  validation {
    condition     = var.key_pair_name == null ? true : length(trimspace(var.key_pair_name)) > 0
    error_message = "key_pair_name must be null or a non-empty key pair name."
  }
}

variable "image_id" {
  description = "Ubuntu 24.04 x86_64 ECS image ID with cloud-init support in the selected region."
  type        = string

  validation {
    condition     = length(trimspace(var.image_id)) > 0
    error_message = "image_id must not be empty."
  }
}

variable "instance_type" {
  description = "ECS instance type. A general-purpose 2 vCPU / 4 GiB or larger type is recommended."
  type        = string
  default     = "ecs.g4i.large"
}

variable "instance_charge_type" {
  description = "ECS billing type."
  type        = string
  default     = "PostPaid"

  validation {
    condition     = contains(["PostPaid", "PrePaid"], var.instance_charge_type)
    error_message = "instance_charge_type must be PostPaid or PrePaid."
  }
}

variable "period_unit" {
  description = "Subscription period unit when instance_charge_type is PrePaid."
  type        = string
  default     = "Month"

  validation {
    condition     = contains(["Month", "Year"], var.period_unit)
    error_message = "period_unit must be Month or Year."
  }
}

variable "period" {
  description = "Subscription duration when instance_charge_type is PrePaid."
  type        = number
  default     = 1
}

variable "system_volume_type" {
  description = "ECS system volume type."
  type        = string
  default     = "ESSD_FlexPL"

  validation {
    condition     = contains(["PTSSD", "ESSD_PL0", "ESSD_FlexPL", "TSSD_TL0"], var.system_volume_type)
    error_message = "system_volume_type must be one of PTSSD, ESSD_PL0, ESSD_FlexPL, or TSSD_TL0."
  }
}

variable "system_volume_size_gib" {
  description = "ECS system volume size in GiB."
  type        = number
  default     = 40

  validation {
    condition     = var.system_volume_size_gib >= 40
    error_message = "system_volume_size_gib must be at least 40."
  }
}

variable "eip_charge_type" {
  description = "EIP billing method."
  type        = string
  default     = "PayByTraffic"

  validation {
    condition     = contains(["PayByTraffic", "PayByBandwidth"], var.eip_charge_type)
    error_message = "eip_charge_type must be PayByTraffic or PayByBandwidth."
  }
}

variable "eip_bandwidth_mbps" {
  description = "Maximum EIP bandwidth in Mbps."
  type        = number
  default     = 5

  validation {
    condition     = var.eip_bandwidth_mbps >= 1 && var.eip_bandwidth_mbps <= 200
    error_message = "eip_bandwidth_mbps must be between 1 and 200."
  }
}

variable "application_port" {
  description = "TCP port exposed by Open WebUI."
  type        = number
  default     = 8080

  validation {
    condition     = var.application_port >= 1024 && var.application_port <= 65535
    error_message = "application_port must be between 1024 and 65535."
  }
}

variable "tags" {
  description = "Additional tags applied to supported resources."
  type        = map(string)
  default = {
    Environment = "personal"
  }
}
