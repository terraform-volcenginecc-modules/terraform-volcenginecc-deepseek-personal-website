output "site_url" {
  description = "Open WebUI HTTP URL. Keep access restricted because TLS is not enabled in this version."
  value       = "http://${module.open_webui.public_ip}:${var.application_port}"
}

output "public_ip" {
  description = "Public IPv4 address assigned to the ECS instance."
  value       = module.open_webui.public_ip
}

output "instance_id" {
  description = "ECS instance ID."
  value       = module.open_webui.instance_id
}

output "vpc_id" {
  description = "Created or reused VPC ID."
  value       = module.network.vpc_id
}

output "subnet_id" {
  description = "Created or reused subnet ID."
  value       = module.network.subnet_id
}

output "security_group_id" {
  description = "Security group ID attached to the ECS instance."
  value       = module.network.security_group_id
}

output "ark_setup" {
  description = "Non-sensitive values to enter in Open WebUI after the first administrator signs up."
  value = {
    base_url = "https://ark.${var.region}.volces.com/api/v3"
    note     = "Use the Base URL for your Ark region and the enabled DeepSeek model ID. Enter the API key only in Open WebUI."
  }
}
