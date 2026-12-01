# Non-sensitive deployment parameters. Supply cloud credentials through environment variables.
# 非敏感部署参数；云凭据通过环境变量提供，不填写密码或模型 API Key。
region  = "cn-beijing"
zone_id = "cn-beijing-a"

# Required before deployment: an Ubuntu 24.04 x86_64 image with cloud-init in the target region.
# 必填：部署前填写目标地域的 Ubuntu 24.04 x86_64 镜像 ID，留空会阻止 Plan。
image_id = ""

# Required before deployment: the administrator's actual public IPv4 /32.
# 必填：部署前填写管理员真实公网出口 IPv4 /32；留空会阻止 Plan。
site_access_cidrs = []

name_prefix  = "deepseek-site"
project_name = "default"

# To reuse a VPC/subnet, edit this file following the README reuse section.
# Reuse does not adopt or delete the externally managed network.
create_vpc  = true
vpc_cidr    = "192.168.0.0/16"
subnet_cidr = "192.168.1.0/24"

instance_type        = "ecs.g4i.large"
instance_charge_type = "PostPaid"

system_volume_type     = "ESSD_FlexPL"
system_volume_size_gib = 40

eip_charge_type    = "PayByTraffic"
eip_bandwidth_mbps = 5

application_port = 8080

# SSH is disabled by default. To enable it, set a restricted /32 and an existing key pair.
# SSH 默认关闭；启用时填写可信公网 /32 和目标地域已有的密钥对名称。
enable_ssh       = false
ssh_access_cidrs = []
ecs_login_method = "key_pair"
key_pair_name    = null
# For password login, select "password" and supply TF_VAR_ecs_password through the environment.
# 密码登录选择 "password"，仅通过 TF_VAR_ecs_password 提供密码，不在本文件中赋值。

tags = {
  Environment = "personal"
}
