output "instance_id" {
  description = "ECS instance ID."
  value       = volcenginecc_ecs_instance.main.instance_id
}

output "public_ip" {
  description = "EIP assigned to the ECS instance."
  value       = volcenginecc_ecs_instance.main.eip_address.ip_address
}
