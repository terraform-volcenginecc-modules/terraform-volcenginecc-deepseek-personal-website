variable "name_prefix" {
  description = "Prefix used for network resource names."
  type        = string
}

variable "project_name" {
  description = "Volcengine project name."
  type        = string
}

variable "zone_id" {
  description = "Availability zone used by the subnet."
  type        = string
}

variable "create_vpc" {
  description = "Whether to create a VPC and subnet."
  type        = bool
}

variable "existing_vpc_id" {
  description = "Existing VPC ID."
  type        = string
  default     = null
}

variable "existing_subnet_id" {
  description = "Existing subnet ID."
  type        = string
  default     = null
}

variable "vpc_cidr" {
  description = "New VPC IPv4 CIDR."
  type        = string
}

variable "subnet_cidr" {
  description = "New subnet IPv4 CIDR."
  type        = string
}

variable "application_port" {
  description = "TCP port exposed by Open WebUI."
  type        = number
}

variable "site_access_cidrs" {
  description = "IPv4 CIDRs allowed to access Open WebUI."
  type        = list(string)
}

variable "ssh_access_cidrs" {
  description = "额外的 SSH IPv4 来源；代码固定放行控制台私网来源 100.64.0.0/10。"
  type        = list(string)
}

variable "common_tags" {
  description = "Tags applied to supported network resources."
  type        = map(string)
}
