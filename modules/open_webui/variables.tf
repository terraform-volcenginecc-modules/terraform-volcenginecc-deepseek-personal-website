variable "name_prefix" {
  description = "Prefix used for ECS resource names."
  type        = string
}

variable "project_name" {
  description = "Volcengine project name."
  type        = string
}

variable "zone_id" {
  description = "Availability zone for the ECS instance."
  type        = string
}

variable "vpc_id" {
  description = "VPC ID attached to the primary network interface."
  type        = string
}

variable "subnet_id" {
  description = "Subnet ID attached to the primary network interface."
  type        = string
}

variable "security_group_id" {
  description = "Security group ID attached to the primary network interface."
  type        = string
}

variable "image_id" {
  description = "Ubuntu 24.04 ECS image ID."
  type        = string
}

variable "instance_type" {
  description = "ECS instance type."
  type        = string
}

variable "instance_charge_type" {
  description = "ECS instance billing type."
  type        = string
}

variable "period" {
  description = "Subscription duration."
  type        = number
}

variable "period_unit" {
  description = "Subscription duration unit."
  type        = string
}

variable "ecs_login_method" {
  description = "ECS login credential: key_pair or password."
  type        = string
  default     = "key_pair"
  nullable    = false

  validation {
    condition     = contains(["key_pair", "password"], var.ecs_login_method)
    error_message = "ecs_login_method must be key_pair or password."
  }
}

variable "ecs_password" {
  description = "Initial ECS root password; sensitive but still stored in Terraform Plan/State."
  type        = string
  default     = null
  sensitive   = true
}

variable "key_pair_name" {
  description = "Optional ECS key pair name."
  type        = string
  default     = null
}

variable "system_volume_type" {
  description = "System volume type."
  type        = string
}

variable "system_volume_size_gib" {
  description = "System volume size in GiB."
  type        = number
}

variable "eip_charge_type" {
  description = "EIP billing method."
  type        = string
}

variable "eip_bandwidth_mbps" {
  description = "EIP bandwidth in Mbps."
  type        = number
}

variable "application_port" {
  description = "Open WebUI listening port."
  type        = number
}

variable "common_tags" {
  description = "Tags applied to the ECS instance."
  type        = map(string)
}
