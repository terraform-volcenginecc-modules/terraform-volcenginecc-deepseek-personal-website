# Deployment parameters. Supply cloud credentials through environment variables.
# 发布参数模板；密码占位保持为空，不提交填写后的密码或模型 API Key。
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

# SSH is disabled by default. To enable it, set enable_ssh and a restricted /32.
# SSH 默认关闭；启用时设置 enable_ssh 并填写可信公网 /32。
enable_ssh       = false
ssh_access_cidrs = []
ecs_login_method = "password"
ecs_password     = ""
key_pair_name    = null
# Required: fill ecs_password locally before deployment; keep it empty in the published template.
# 必填：部署前在本地填写 ecs_password；公开模板保持空值，空密码会阻止 Plan。
# To use TF_VAR_ecs_password instead, remove the ecs_password assignment above first.
# 如使用 TF_VAR_ecs_password，先删除上方 ecs_password 赋值项，避免覆盖环境变量。

tags = {
  Environment = "personal"
}
