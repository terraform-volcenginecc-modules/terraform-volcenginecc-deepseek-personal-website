output "vpc_id" {
  description = "Created or reused VPC ID."
  value       = local.vpc_id
}

output "subnet_id" {
  description = "Created or reused subnet ID."
  value       = local.subnet_id
}

output "security_group_id" {
  description = "Security group ID."
  value       = volcenginecc_vpc_security_group.main.security_group_id
}
