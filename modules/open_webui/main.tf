locals {
  tags = [
    for key in sort(keys(var.common_tags)) : {
      key   = key
      value = var.common_tags[key]
    }
  ]

  bootstrap_script = templatefile("${path.module}/templates/bootstrap.sh.tftpl", {
    application_port = var.application_port
  })
}

resource "volcenginecc_ecs_instance" "main" {
  lifecycle {
    precondition {
      condition     = var.ecs_login_method == "password" ? var.ecs_password != null : var.ecs_password == null
      error_message = "ecs_password is required in password mode and must be unset in key_pair mode."
    }
  }

  instance_name        = "${var.name_prefix}-ecs"
  description          = "Open WebUI personal site backed by Volcengine Ark"
  project_name         = var.project_name
  instance_type        = var.instance_type
  instance_charge_type = var.instance_charge_type
  # volcenginecc 0.0.77 accepts Month only; preserve year inputs as months.
  period                    = var.instance_charge_type == "PrePaid" ? (var.period_unit == "Year" ? var.period * 12 : var.period) : null
  period_unit               = var.instance_charge_type == "PrePaid" ? "Month" : null
  auto_pay                  = var.instance_charge_type == "PrePaid" ? true : null
  auto_renew                = false
  spot_strategy             = "NoSpot"
  status                    = "RUNNING"
  stopped_mode              = "KeepCharging"
  deletion_protection       = false
  install_run_command_agent = true
  zone_id                   = var.zone_id

  image = {
    image_id = var.image_id
  }

  primary_network_interface = {
    ipv_6_address_count = 0
    security_group_ids  = [var.security_group_id]
    subnet_id           = var.subnet_id
    vpc_id              = var.vpc_id
  }

  system_volume = {
    delete_with_instance = true
    size                 = var.system_volume_size_gib
    volume_type          = var.system_volume_type
  }

  eip_address = {
    bandwidth_mbps        = var.eip_bandwidth_mbps
    bandwidth_package_id  = ""
    charge_type           = var.eip_charge_type
    isp                   = "BGP"
    release_with_instance = true
  }

  # Linux RunInstances gives key pairs precedence over passwords. Send one only.
  password = var.ecs_login_method == "password" ? var.ecs_password : null

  key_pair = var.ecs_login_method == "key_pair" && var.key_pair_name != null ? {
    key_pair_name = var.key_pair_name
  } : null

  user_data = base64encode(local.bootstrap_script)
  tags      = local.tags
}
