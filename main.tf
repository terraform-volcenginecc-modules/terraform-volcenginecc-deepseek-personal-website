module "network" {
  source = "./modules/network"

  name_prefix        = var.name_prefix
  project_name       = var.project_name
  zone_id            = var.zone_id
  create_vpc         = var.create_vpc
  existing_vpc_id    = var.existing_vpc_id
  existing_subnet_id = var.existing_subnet_id
  vpc_cidr           = var.vpc_cidr
  subnet_cidr        = var.subnet_cidr
  application_port   = var.application_port
  site_access_cidrs  = var.site_access_cidrs
  enable_ssh         = var.enable_ssh
  ssh_access_cidrs   = var.ssh_access_cidrs
  common_tags        = local.common_tags
}

resource "time_sleep" "wait_for_network_cleanup" {
  depends_on = [module.network]

  # ECS deletion can finish before its network interface is fully released.
  # No create_duration: this delay applies only during destruction.
  destroy_duration = "${var.network_destroy_wait_seconds}s"

  # Terraform 1.5.7 variable validations can only reference their own variable.
  # Check related inputs here so invalid combinations fail the plan, not warn.
  lifecycle {
    precondition {
      condition     = !var.enable_ssh || length(var.ssh_access_cidrs) > 0
      error_message = "ssh_access_cidrs must contain 1-20 valid IPv4 CIDRs when enable_ssh is true."
    }

    precondition {
      condition     = !var.enable_ssh || var.ecs_login_method != "key_pair" || var.key_pair_name != null
      error_message = "key_pair_name must be set when SSH is enabled with ecs_login_method = key_pair."
    }

    precondition {
      condition     = var.ecs_login_method == "password" ? var.ecs_password != null : var.ecs_password == null
      error_message = "Set ecs_password for password mode; leave ecs_password null or unset for key_pair mode."
    }

    precondition {
      condition = (
        var.instance_charge_type != "PrePaid" ||
        (var.period_unit == "Month" && contains([1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 24, 36, 48, 60], var.period)) ||
        (var.period_unit == "Year" && contains([1, 2, 3, 4, 5], var.period))
      )
      error_message = "period must be valid for the selected PrePaid period_unit."
    }
  }
}

module "open_webui" {
  source     = "./modules/open_webui"
  depends_on = [time_sleep.wait_for_network_cleanup]

  name_prefix            = var.name_prefix
  project_name           = var.project_name
  zone_id                = var.zone_id
  vpc_id                 = module.network.vpc_id
  subnet_id              = module.network.subnet_id
  security_group_id      = module.network.security_group_id
  image_id               = var.image_id
  instance_type          = var.instance_type
  instance_charge_type   = var.instance_charge_type
  period                 = var.period
  period_unit            = var.period_unit
  ecs_login_method       = var.ecs_login_method
  ecs_password           = var.ecs_password
  key_pair_name          = var.key_pair_name
  system_volume_type     = var.system_volume_type
  system_volume_size_gib = var.system_volume_size_gib
  eip_charge_type        = var.eip_charge_type
  eip_bandwidth_mbps     = var.eip_bandwidth_mbps
  application_port       = var.application_port
  common_tags            = local.common_tags
}
