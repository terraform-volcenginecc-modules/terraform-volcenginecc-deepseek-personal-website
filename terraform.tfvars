# 北京地域的案例参数，云资源凭据由平台或环境变量注入。
# 镜像和网站来源需替换为自己的值；本文件不包含密码或模型 API Key。
region  = "cn-beijing"
zone_id = "cn-beijing-a"

# 镜像 ID 占位符：部署前替换为目标地域的 Ubuntu 24.04 x86_64 镜像。
image_id = "image-xxxxxxxxxxxxxxxx"

# 文档示例网段，不是真实访问者地址；部署前替换为自己的公网出口 IPv4。
# 空列表会阻止 Plan；如需允许所有 IPv4 来源，显式填写 ["0.0.0.0/0"]。
site_access_cidrs = ["203.0.113.10/32"]

name_prefix  = "deepseek-site"
project_name = "default"

# 案例新建 VPC 和子网；复用网络时关闭开关并填写自己的两个网络 ID。
create_vpc         = true
existing_vpc_id    = null
existing_subnet_id = null
vpc_cidr           = "192.168.0.0/16"
subnet_cidr        = "192.168.1.0/24"

instance_type        = "ecs.g4i.large"
instance_charge_type = "PostPaid"
# 按量计费时以下订阅周期参数不发送到 ECS 创建接口。
period_unit = "Month"
period      = 1

system_volume_type     = "ESSD_FlexPL"
system_volume_size_gib = 40

eip_charge_type    = "PayByTraffic"
eip_bandwidth_mbps = 5
application_port   = 8080

# ECS 删除后等待网卡释放，再删除网络资源。
network_destroy_wait_seconds = 120

# SSH 由代码固定开启，自动放行控制台私网来源 100.64.0.0/10。
# 从本地 SSH 登录时，将自己的公网出口网段加入额外来源。
ssh_access_cidrs = []
ecs_login_method = "password"
ecs_password     = null
key_pair_name    = null

# 密码模式：将 ecs_password 的 null 替换为实际密码；平台部署在参数页填写。
# 密钥模式：ecs_password 保持 null，填写目标地域已有的 key_pair_name。
# 交付文件不保存真实密码；模型 API Key 仅在 Open WebUI 服务端配置。

tags = {
  Environment = "personal"
}
