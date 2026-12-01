# 一键部署 Open WebUI 个人 AI 站点

本方案使用 Terraform 在火山引擎上部署 Open WebUI，为个人或小团队提供可接入 OpenAI 兼容模型 API 的聊天网站。模型推理由外部服务提供，ECS 只运行 Web 应用，无需 GPU 或本地模型权重。管理员可以接入火山方舟或其他 OpenAI 兼容模型服务，并在同一界面切换模型。

[English](README.md)

## 1. 业务背景

个人使用托管大模型时，往往需要一个统一的聊天入口，集中管理模型连接、用户账号和历史会话。Open WebUI 提供这样的界面；云服务器负责运行网站，模型服务负责推理，两者可以独立选择。

本方案适用于个人 AI 助手、小团队共享站点和多模型聊天：

- **统一入口**：通过浏览器使用 Open WebUI，在已配置的模型之间切换。
- **按需接入**：不绑定单一模型厂商，优先使用 Open WebUI 支持的 OpenAI 兼容接口。
- **轻量部署**：使用 CPU ECS、Python 虚拟环境和 systemd，无需拉取 Docker 镜像。
- **持久保存**：账号、连接配置和聊天记录保存在系统盘，ECS 重启后保留。
- **基础设施可复现**：Terraform 管理网络、安全组、ECS 和公网 IP，支持创建与销毁。

站点默认通过 HTTP `8080` 端口访问，安全组应仅允许管理员或可信用户网段。HTTP 不加密登录凭据和聊天内容，面向互联网使用时应配置 HTTPS。域名、证书、反向代理和高可用可根据业务需要另行配置。

## 2. 方案概述

Terraform 新建普通 VPC 和子网，或引用已有网络，再创建安全组与带 EIP 的 ECS。ECS 使用 Ubuntu 24.04，在 Python venv 内通过火山 PyPI 镜像安装 Open WebUI，由 systemd 托管服务。

部署后，管理员在 Open WebUI 中创建首个账号、关闭开放注册，并配置模型服务的 Base URL、API Key 和模型 ID。模型 API Key 只在应用管理界面输入，不进入 Terraform 配置、Plan、State、启动脚本或部署日志。

```mermaid
flowchart LR
    User["管理员 / 可信用户浏览器"]
    Provider["外部模型服务<br/>OpenAI 兼容 API"]
    EIP["ECS EIP"]
    subgraph VPC["普通 VPC"]
        SG["安全组<br/>可信网段"]
        subgraph ECS["CPU ECS · Ubuntu 24.04"]
            WebUI["Open WebUI<br/>Python venv + systemd"]
            Data[("系统盘<br/>账号、配置、聊天记录")]
        end
    end
    User -->|"受限 HTTP · 默认 8080"| EIP
    EIP --> SG
    SG --> WebUI
    WebUI -->|"HTTPS 模型请求"| Provider
    WebUI --> Data
```

本方案使用普通 VPC + ECS EIP：`support_ipv_4_gateway = false`，公网访问通过 EIP 实现。复用网络时，确认子网所属 VPC、可用区和 EIP 公网连通能力。

聊天使用远端模型 API，默认关闭 Ollama 接口和文档向量检索，无需下载本地推理或嵌入模型。知识库检索和本地模型服务可根据业务需要另行配置。

费用主要来自 ECS、系统盘、EIP 的带宽或流量，以及外部模型服务调用。具体价格取决于地域、规格、计费方式和使用量，以各云平台报价为准。当前 ECS 配置停机仍保留计费，停止应用或关闭网页不会释放基础设施费用。

## 3. IaC 设计

### 3.1 资源清单

| Terraform 资源 | 用途 | 创建与销毁行为 |
|---|---|---|
| `volcenginecc_vpc_vpc` | 普通 VPC | 仅在 `create_vpc = true` 时管理 |
| `volcenginecc_vpc_subnet` | ECS 所在子网 | 仅在 `create_vpc = true` 时管理 |
| `volcenginecc_vpc_security_group` | 应用端口、可选 SSH 入站规则与出站规则 | 始终创建 |
| `time_sleep.wait_for_network_cleanup` | ECS 删除后等待网卡异步释放 | 创建不等待；销毁默认等待 120 秒，不产生云资源 |
| `volcenginecc_ecs_instance` | CPU 实例、系统盘、主网卡、EIP、启动脚本和云助手 | 始终创建；EIP 与系统盘随实例释放 |

新建网络的初始 Plan 包含 **5 项资源**；复用网络包含 **3 项资源**。EIP、系统盘和主网卡由 ECS 资源内嵌管理，不单独增加 Terraform 资源数量。已有 VPC 和子网只被引用，不会被本方案接管或删除。

```mermaid
flowchart LR
    VPC["VPC"] --> Subnet["子网"] --> SG["安全组"]
    SG --> Wait["time_sleep<br/>创建不等待"] --> ECS["ECS + EIP + 系统盘"]
```

创建顺序为 VPC → 子网 → 安全组 → 等待资源 → ECS，使用 Terraform 默认并发度即可。销毁顺序相反，ECS 删除后默认等待 120 秒再删除安全组和网络。固定等待只能降低网卡回收冲突的概率；如仍有异步占用，应核查云侧状态后继续销毁。

Open WebUI 账号、模型连接与模型服务资源不由 Terraform 管理。

### 3.2 工程结构

```text
.
├── README.md
├── README.zh-CN.md
├── LICENSE
├── SECURITY.md
├── main.tf
├── variables.tf
├── outputs.tf
├── providers.tf
├── versions.tf
├── locals.tf
├── .terraform.lock.hcl
├── terraform.tfvars
├── modules/
│   ├── network/
│   └── open_webui/
│       └── templates/bootstrap.sh.tftpl
└── scripts/
    ├── check.sh
    └── verify.sh
```

`terraform.tfvars` 用于配置非敏感部署参数，云凭证通过环境变量提供。Provider 在根模块配置，子模块声明依赖。云上资源栈由平台管理 State；本地部署建议配置加密、按环境隔离的远端 State。

要求 Terraform `>= 1.5.7`；Provider 固定为 `volcengine/volcenginecc = 0.0.77` 和 `hashicorp/time = 0.14.2`。跨变量关联约束通过 `lifecycle.precondition` 校验，兼容 Terraform 1.5.7。

### 3.3 核心代码示例

以下为现有实现节选，完整代码以对应文件为准。

**销毁等待与实例依赖（`main.tf`）：**

```hcl
resource "time_sleep" "wait_for_network_cleanup" {
  depends_on       = [module.network]
  destroy_duration = "${var.network_destroy_wait_seconds}s"
  # 完整资源还包含 SSH、登录方式及购买周期的 precondition。
}

module "open_webui" {
  source     = "./modules/open_webui"
  depends_on = [time_sleep.wait_for_network_cleanup]
  # 其余参数由根模块传入。
}
```

**ECS 二选一登录凭据（`modules/open_webui/main.tf`）：**

```hcl
password = var.ecs_login_method == "password" ? var.ecs_password : null

key_pair = var.ecs_login_method == "key_pair" && var.key_pair_name != null ? {
  key_pair_name = var.key_pair_name
} : null
```

**在线安装（`modules/open_webui/templates/bootstrap.sh.tftpl`）：**

```bash
python3 -m venv "$INSTALL_DIR/venv"
"$INSTALL_DIR/venv/bin/pip" install open-webui \
  -i https://mirrors.ivolces.com/pypi/simple/ \
  --trusted-host mirrors.ivolces.com
```

启动脚本还会创建无登录权限的 `openwebui` 服务用户、在 ECS 内生成 `WEBUI_SECRET_KEY`、配置 systemd 自启动，并检查 `/health`。应用数据目录为 `/var/lib/open-webui`，配置目录为 `/etc/open-webui`，初始化日志为 `/var/log/open-webui-bootstrap.log`。安装命令不固定 Open WebUI 版本，实际版本以部署时安装结果为准。

## 4. 使用说明

### 4.1 云上部署

#### 4.1.1 准备权限

准备火山引擎账号、目标地域的资源配额，以及 Terraform 执行身份。执行身份需要对方案涉及的 VPC、子网、安全组、ECS、EIP、系统盘和网卡具备查询及所需的创建、修改、删除权限；启用密钥登录时，还需读取已有密钥对。按实际资源范围授予权限，不将模型 API Key 用作云资源凭证。

选择支持 cloud-init 的 Ubuntu 24.04 x86_64 镜像，确认目标可用区有对应实例规格和系统盘库存。建议从 2 vCPU / 4 GiB 或更高配置开始，容量根据并发用户和历史数据量调整。

#### 4.1.2 选择模板

在火山引擎 InfraManager 中选择本方案的 Terraform 模板，或导入本工程代码创建资源栈。

选择满足版本要求的 Terraform 和工程锁定的 Provider。选择新建网络或复用网络，并准备管理员的公网出口 IP，用于设置访问白名单。

#### 4.1.3 创建资源栈

根据目标地域和部署需求填写以下变量，默认值见 `variables.tf`。

| 名称 | 说明 | 默认值 |
|---|---|---|
| `region` | 火山引擎地域 | 必填 |
| `zone_id` | ECS 与子网可用区 | 必填 |
| `image_id` | Ubuntu 24.04 x86_64、支持 cloud-init 的镜像 ID | 必填 |
| `site_access_cidrs` | 应用访问白名单，首次部署使用管理员公网 `/32` | 必填 |
| `name_prefix` | 资源名称前缀 | `deepseek-site` |
| `project_name` | 火山引擎项目 | `default` |
| `create_vpc` | 是否新建 VPC 和子网 | `true` |
| `existing_vpc_id` | 复用的 VPC ID | `null` |
| `existing_subnet_id` | 复用的子网 ID | `null` |
| `vpc_cidr` | 新建 VPC 网段 | `192.168.0.0/16` |
| `subnet_cidr` | 新建子网网段 | `192.168.1.0/24` |
| `network_destroy_wait_seconds` | ECS 删除后的网络清理等待秒数，非负整数 | `120` |
| `enable_ssh` | 是否开放 SSH 端口 | `false` |
| `ssh_access_cidrs` | SSH 访问白名单 | `[]` |
| `ecs_login_method` | 登录方式：`key_pair` 或 `password` | `key_pair` |
| `ecs_password` | 初始 root 密码；发布文件留空，部署前在本地填写 | `null`（敏感） |
| `key_pair_name` | 当前地域已有的 ECS 密钥对名称 | `null` |
| `instance_type` | ECS 规格 | `ecs.g4i.large` |
| `instance_charge_type` | `PostPaid` 按量或 `PrePaid` 包年包月 | `PostPaid` |
| `period_unit` | 包年包月单位：`Month` 或 `Year` | `Month` |
| `period` | 包年包月购买时长 | `1` |
| `system_volume_type` | 系统盘类型 | `ESSD_FlexPL` |
| `system_volume_size_gib` | 系统盘容量，至少 40 GiB | `40` |
| `eip_charge_type` | `PayByTraffic` 或 `PayByBandwidth` | `PayByTraffic` |
| `eip_bandwidth_mbps` | EIP 带宽上限，1–200 Mbps | `5` |
| `application_port` | Open WebUI TCP 端口 | `8080` |
| `tags` | 附加标签 | `{ Environment = "personal" }` |

包年包月的 `Year` 输入会先换算为月数，传给仅接受 `Month` 的锁定 Provider；例如 `period_unit = "Year"`、`period = 3` 对应 36 个月。按量计费不会传入包年包月专属字段。

首次创建前设置应用和 SSH 访问白名单，建议使用管理员公网 IP 的 `/32` 网段。首次管理员注册完成前，不要将应用入口向所有公网地址开放。

选择密码登录时，部署前在本地 `terraform.tfvars` 填写 `ecs_password`，公开模板中的密码保持为空。密码会进入 Terraform 的 Plan/State，应限制填写后的文件及 Plan/State 的访问权限，不提交实际密码。模型 API Key 在应用部署后配置。

#### 4.1.4 部署验证

等待资源栈操作完成，读取 `site_url`，从白名单内的机器验证：

```bash
./scripts/verify.sh 'http://ECS_PUBLIC_IP:8080'
```

替换实际公网 IP 和端口。脚本检查 `/health` 可用，以及匿名访问聊天接口返回 `401` 或 `403`。ECS 创建后会继续安装应用，待健康检查通过，再按 4.3 配置模型并完成对话验证。

### 4.2 本地部署

#### 4.2.1 环境准备

安装符合版本要求的 Terraform，在 Bash 终端中进入工程目录，准备云凭证和 `terraform.tfvars`。通过环境变量配置火山引擎 Access Key 和 Secret Key：

```bash
read -rsp 'Volcengine Access Key: ' VOLCENGINE_ACCESS_KEY
printf '\n'
read -rsp 'Volcengine Secret Key: ' VOLCENGINE_SECRET_KEY
printf '\n'
export VOLCENGINE_ACCESS_KEY VOLCENGINE_SECRET_KEY
```

在同一终端中执行后续 Terraform 命令。不要将云凭证或模型 API Key 写入 `.tf` 或 `.tfvars`，不要提交填写后的 ECS 密码。

直接编辑随工程交付的 `terraform.tfvars`，填写地域、可用区、镜像、访问网段，并检查实例与磁盘规格。镜像 ID 和应用白名单默认留空，部署前必须填写实际镜像 ID 和管理员公网 `/32`，否则 Plan 会被阻断；SSH 默认关闭。所有场景均修改这一文件中的现有参数，避免重复定义同名变量。

交付的 `terraform.tfvars` 选择密码登录，并预留 `ecs_password = ""`。执行 Terraform 前，按 4.2.2 的密码登录步骤填写初始 root 密码。

首次部署或 Provider 依赖变化后执行 `terraform init`，确保终端可以访问所需的 Provider 安装源。

#### 4.2.2 场景化部署示例

**场景一：新建网络，使用密钥登录。**

在 `terraform.tfvars` 中设置或更新：

```hcl
create_vpc       = true
ecs_login_method = "key_pair"
ecs_password     = null
key_pair_name    = "YOUR_EXISTING_KEY_PAIR"
enable_ssh       = true

# 文档示例地址，必须替换为管理员真实公网出口 IPv4。
site_access_cidrs = ["203.0.113.10/32"]
ssh_access_cidrs  = ["203.0.113.10/32"]
```

密钥对必须已在目标地域创建，并保管对应私钥。执行前清理密码环境变量：

```bash
unset TF_VAR_ecs_password
```

**场景二：使用密码登录。**

设置 `ecs_login_method = "password"`；需要 SSH 时设置 `enable_ssh = true` 和受限 `ssh_access_cidrs`。本模块只发送密码，已有 `key_pair_name` 在密码模式下不发送。

在本地 `terraform.tfvars` 中填写 `ecs_password`。密码要求 8–30 个允许的 ASCII 字符，至少包含大写、小写、数字、特殊字符中的三类，不能以 `/` 或 `$6$` 开头；具体允许字符见 `variables.tf`。空密码会阻止 Plan，发布文件必须保留空占位值。

如改用环境变量，先删除 `terraform.tfvars` 中的 `ecs_password` 赋值项，再读取密码；文件中的赋值（包括空字符串）会覆盖环境变量：

```bash
read -rsp 'ECS root 登录密码: ' TF_VAR_ecs_password
printf '\n'
export TF_VAR_ecs_password
```

每次对密码模式环境执行 Plan/Apply，都应提供相同密码。`sensitive` 仅隐藏终端显示，不能从填写后的 tfvars 或保存的 Plan/State 中移除密码。使用环境变量时，完成操作后执行 `unset TF_VAR_ecs_password`。ECS 登录凭据与 Open WebUI 管理员账号独立。

**场景三：复用已有网络。**

在同一 `terraform.tfvars` 中修改：

```hcl
create_vpc         = false
existing_vpc_id    = "vpc-xxxxxxxx"
existing_subnet_id = "subnet-xxxxxxxx"
```

替换为同一地域、匹配可用区且具备公网连通能力的 VPC/子网组合。初始 Plan 应为 3 项。切回新建网络时删除两个已有 ID 或设为 `null`。

**执行部署：**

先完成参数检查和上述登录凭据准备，再运行：

```bash
(
  set -e
  terraform init -input=false
  terraform fmt -check -recursive
  terraform validate
  terraform plan -input=false -out=tfplan
)
```

查看 Plan 中的资源、访问网段和替换操作，确认后执行保存的计划。应用保存的 Plan 不会再次弹出确认：

```bash
(
  set -e
  terraform apply -input=false tfplan
  terraform output -raw site_url
)
```

已审查部署参数，需要自动确认时，可使用以下命令：

```bash
(
  set -e
  terraform init -input=false
  terraform apply -input=false -auto-approve
  terraform output -raw site_url
)
```

不要上传 State、保存的 Plan 或未脱敏 JSON。开启 SSH 后，可按选择的方式登录：

```bash
ssh -i /path/to/private-key root@ECS_PUBLIC_IP
ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no root@ECS_PUBLIC_IP
```

两条命令分别对应密钥和密码方式；替换私钥路径及公网 IP。`enable_ssh = false` 只关闭安全组 SSH 入站，云助手仍可用。

#### 4.2.3 部署预期结果

| 输出 | 说明 |
|---|---|
| `site_url` | Open WebUI HTTP 地址，默认 `http://公网IP:8080` |
| `public_ip` | ECS 公网 IPv4 |
| `instance_id` | ECS 实例 ID |
| `vpc_id` | 新建或复用的 VPC ID |
| `subnet_id` | 新建或复用的子网 ID |
| `security_group_id` | 本方案创建的安全组 ID |
| `ark_setup` | 方舟连接配置提示，不包含敏感信息 |

`ark_setup` 根据 ECS 地域拼接示例地址；实际方舟接入地域应以模型服务为准，不要求与 ECS 地域相同。输出中不包含模型 API Key。

ECS 创建后还需完成在线安装，耗时取决于网络和软件包解析。打开网站后应先注册管理员，再配置 API 连接；部署成功不会自动产生可用模型。

#### 4.2.4 部署后验证

运行静态检查及公网应用检查：

```bash
./scripts/check.sh
./scripts/verify.sh
```

也可从实际访问机器执行有超时限制的最小检查：

```bash
SITE_URL="$(terraform output -raw site_url)"
curl -i --connect-timeout 3 --max-time 10 "$SITE_URL/health"
```

预期返回 `HTTP 200` 和 `{"status":true}`。本机健康检查只证明服务运行，不能代替公网、账号登录或真实模型对话验证。

生命周期验证依次执行：创建 → 连续两次无变更 Plan → 原地修改并 Apply → 业务回归 → 再连续两次无变更 Plan。每次检查使用：

```bash
terraform plan -input=false -detailed-exitcode
```

退出码 `0` 表示无变更，`2` 表示有变更，`1` 表示错误。可用安全组白名单变更验证原地更新。当前锁定 Provider 下，修改 ECS 内嵌 EIP 带宽可能触发实例替换，不能将带宽变更当作已支持的原地修改；出现替换时先审查与备份。

完成基础检查后，验证管理员登录、模型对话和所选 ECS 登录方式；需要检查重启恢复时，按 4.4 保存数据并执行恢复检查。

#### 4.2.5 销毁资源

销毁前将需要保留的数据备份到 ECS 之外。系统盘随实例删除，Open WebUI 账号、模型配置和聊天记录不能通过 Terraform 重建恢复。

确认已完成备份后，执行以下命令销毁资源：

```bash
(
  set -e
  terraform destroy -input=false -auto-approve
)
```

如需人工确认，去掉 `-auto-approve`。密码模式应先按 4.2.2 提供原密码。云上部署通过资源栈执行销毁。

如果子网或安全组仍被回收中的网卡占用，确认网卡解绑后重新执行销毁。完成后检查 Terraform State 和云控制台，确认本方案创建的资源已释放；复用的外部网络应保留。

### 4.3 API 接入与多用户使用

1. 从白名单地址打开 `site_url`，创建首个 Open WebUI 账号并确认管理员角色。
2. 在管理设置中确认开放注册已关闭；如仍开启，立即关闭。
3. 进入 **管理面板 → 设置 → 连接**，添加所需的 **OpenAI 兼容连接**，填写模型服务的 Base URL 和 API Key。
4. 禁用或删除不使用、不可达的连接。默认 `https://api.openai.com/v1` 若不使用，应禁用或删除，避免模型列表刷新时等待超时。
5. 获取模型列表；若服务不提供兼容的 `/models`，按当前 Open WebUI 版本界面手动填写服务端要求的模型 ID。
6. 保存后重新打开连接设置，确认启用的连接正确；选择模型，完成一次真实对话，并在模型服务侧核对请求和用量。

以下为接入示例，模型 ID 以各账号实际开通的模型或接入点为准：

| 模型服务 | OpenAI 兼容 Base URL 示例 | 注意事项 |
|---|---|---|
| 火山方舟 | `https://ark.cn-beijing.volces.com/api/v3` | 使用已开通模型的实际服务地域和模型 / 接入点 ID |
| DeepSeek | `https://api.deepseek.com/v1` | 使用该服务的 API Key 和支持的模型 ID |
| 其他兼容服务 | 服务方提供的兼容 Base URL | 核对认证方式、模型列表、流式响应与网络可达性 |

接入时以模型服务的官方文档为准，并确认该接口与所安装的 Open WebUI 版本兼容。

**方舟连接配置检查：**在 **管理面板 → 设置 → 连接** 中禁用或删除默认的 `https://api.openai.com/v1`，仅保留方舟连接。填写方舟 Base URL、API Key 和模型 ID 后，保存并重新进入页面确认；刷新模型列表、完成流式对话，并检查日志中无默认 OpenAI 连接错误。禁用不使用的连接可以避免模型列表刷新和聊天时等待不可达接口。

添加其他用户时，在 **管理面板 → 用户** 中手动创建普通用户，不重新开放公共注册。按需设置可用模型及权限，使用普通用户账号验证登录、模型选择和聊天。多个连接或模型配置完成后，可在聊天界面切换；上游 API Key 的额度与费用仍由站点管理员承担。

默认 Ollama 接口已关闭。如果需要 Open WebUI 的其他后端，应另行准备可达的服务并配置应用；本 Terraform 不创建这些后端。应用 API 的认证和路径也应以实际安装版本为准。

### 4.4 数据备份与运行检查

通过云助手或受限 SSH 在 ECS 上检查服务：

```bash
sudo systemctl status open-webui --no-pager -l
sudo journalctl -u open-webui -n 100 --no-pager
sudo tail -n 200 /var/log/open-webui-bootstrap.log
curl -i --connect-timeout 3 --max-time 10 http://127.0.0.1:8080/health
```

自定义端口时修改检查地址。若本机健康而公网失败，核对安全组白名单和实际出口 IP；若模型列表或提问很慢，结合服务日志检查启用的连接和上游 API 可达性。聊天请求被接受不等于模型已回复，应以完整回复及服务侧调用记录判断。

**一致性备份：**短暂停止服务，将应用数据和配置打包到仅 root 可读的文件，再启动服务：

```bash
(
  set -e
  sudo systemctl stop open-webui
  trap 'sudo systemctl start open-webui' EXIT
  backup_file="/var/tmp/open-webui-backup-$(date +%Y%m%d-%H%M%S).tar.gz"
  sudo install -m 0600 /dev/null "$backup_file"
  sudo tar -czf "$backup_file" -C / var/lib/open-webui etc/open-webui
  printf '备份文件: %s\n' "$backup_file"
)
```

备份可能包含用户数据、模型 API Key 和应用密钥，必须安全传出 ECS、限制访问，并记录 Open WebUI 版本。只在系统盘上保留备份不能抵御实例销毁。本方案不自动创建备份存储。

恢复时准备兼容版本的 Open WebUI，停止服务，将备份恢复到原目录，检查数据目录归属 `openwebui`、配置文件权限及端口，再启动服务并验证管理员登录、历史会话和真实对话。备份恢复不能仅凭 `/health` 判断成功。

systemd 已配置开机启动；验证重启恢复时，先保存业务记录，再重启 ECS，重新检查公网健康、登录、历史记录与模型对话。改动启动模板不会自动让已有 ECS 重新执行 cloud-init；采用新的初始化逻辑前应备份并审查显式替换实例的 Plan。

## 5. 总结

本方案通过火山引擎 ECS 和 Terraform 部署 Open WebUI 个人 AI 站点，提供统一的模型 API 接入、用户管理和聊天界面。可从单台 CPU ECS 起步，按业务需要配置 HTTPS、知识库检索、高可用和自动备份。

相关文档：

- [Open WebUI：连接 OpenAI 兼容服务](https://docs.openwebui.com/getting-started/quick-start/connect-a-provider/starting-with-openai-compatible/)：模型连接配置说明。
