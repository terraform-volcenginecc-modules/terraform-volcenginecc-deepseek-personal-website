# 一键部署 Open WebUI 个人 AI 站点

本方案使用 Terraform 在火山引擎 ECS 上部署 Open WebUI 聊天网站，适合个人或小团队使用。管理员可接入火山方舟等 OpenAI 兼容模型服务；模型在远端推理，ECS 无需 GPU。

## 1. 业务背景

Open WebUI 将模型连接、用户账号和历史会话集中在同一网站，解决以下问题：

- **入口分散**：不同模型服务各有界面，Open WebUI 将已配置模型集中到一个聊天入口。
- **接入重复**：每个服务的地址和凭证不同，管理员统一管理 OpenAI 兼容连接，用户按需切换模型。
- **部署门槛**：本方案使用 CPU ECS、Python 虚拟环境和 systemd，无需准备 GPU 或拉取 Docker 镜像。
- **数据留存**：账号、连接配置和聊天记录保存在系统盘，ECS 重启后保留。
- **环境复现**：Terraform 管理网络、安全组、ECS 和公网 IP，支持创建与销毁。

## 2. 方案概述

Terraform 新建普通 VPC 和子网，或引用已有网络，再创建安全组与带 EIP 的 ECS。ECS 使用 Ubuntu 24.04，在 Python venv 内通过火山 PyPI 镜像安装 Open WebUI，由 systemd 托管服务。

部署后创建管理员、关闭开放注册，再填写模型服务的 Base URL、API Key 和模型 ID。模型 API Key 仅在 Open WebUI 服务端配置。

```mermaid
flowchart LR
    User["管理员 / 可信用户浏览器"]:::main
    Provider["外部模型服务<br/>HTTPS · OpenAI 兼容 API"]:::main
    EIP["ECS EIP<br/>网站默认 HTTP 8080"]:::main
    subgraph VPC["普通 VPC / 子网"]
        SG["安全组<br/>网站来源 / SSH"]:::main
        subgraph ECS["CPU ECS · Ubuntu 24.04"]
            WebUI["Open WebUI<br/>Python venv + systemd"]:::main
            Data[("系统盘<br/>账号、配置、聊天记录")]:::main
            Setup["部署后配置<br/>创建管理员并关闭注册<br/>服务端填写模型 API Key"]:::note
        end
    end
    User --> EIP
    EIP --> SG
    SG --> WebUI
    WebUI --> Provider
    WebUI --> Data
    WebUI -.- Setup

    classDef main fill:#EAF4FF,stroke:#5B8FF9,stroke-width:1px,color:#1F2937
    classDef note fill:#FFFDE7,stroke:#FBC02D,stroke-width:1px,color:#1F2937
    style VPC fill:#F7FBFF,stroke:#A9C9F5,stroke-width:1px,color:#1F2937
    style ECS fill:#F7FBFF,stroke:#A9C9F5,stroke-width:1px,color:#1F2937
    linkStyle default stroke:#6B7280,stroke-width:1.5px,color:#1F2937
```

公网入口由 ECS 的 EIP 提供，普通 VPC 设置为 `support_ipv_4_gateway = false`。站点默认使用 HTTP `8080`，应限制访问来源；正式公网使用前需另行配置 HTTPS，见第 4.4 节。

默认关闭 Ollama 接口和文档向量检索，无需下载本地模型。

费用包括 ECS、系统盘、EIP 和模型调用，以平台报价为准。当前配置停机仍计费，释放资源需执行销毁。

## 3. IaC 设计

### 3.1 资源清单

| Terraform 资源 | 用途 | 创建与销毁行为 |
|---|---|---|
| `volcenginecc_vpc_vpc` | 普通 VPC | 仅在 `create_vpc = true` 时管理 |
| `volcenginecc_vpc_subnet` | ECS 所在子网 | 仅在 `create_vpc = true` 时管理 |
| `volcenginecc_vpc_security_group` | 应用端口与固定启用的 SSH 入站规则 | 始终创建；代码未显式配置出站规则 |
| `time_sleep`（`wait_for_network_cleanup`） | ECS 删除后等待网卡异步释放 | 创建不等待；销毁默认等待 120 秒，不产生云资源 |
| `volcenginecc_ecs_instance` | CPU 实例、系统盘、主网卡、EIP、启动脚本和云助手 | 始终创建；EIP 与系统盘随实例释放 |

新建网络的初始 Plan 包含 **5 项资源**（4 项云资源、1 项等待资源）；复用网络包含 **3 项资源**（2 项云资源、1 项等待资源）。EIP、系统盘和主网卡由 ECS 资源内嵌管理，不单独增加 Terraform 资源数量。已有 VPC 和子网只被引用，不会被本方案接管或删除。本工程没有 Data Source。

```mermaid
flowchart LR
    VPC["VPC"]:::main --> Subnet["子网"]:::main --> SG["安全组"]:::main
    SG --> Wait["time_sleep<br/>创建不等待<br/>销毁默认等待 120 秒"]:::note --> ECS["ECS + EIP + 系统盘"]:::main

    classDef main fill:#EAF4FF,stroke:#5B8FF9,stroke-width:1px,color:#1F2937
    classDef note fill:#FFFDE7,stroke:#FBC02D,stroke-width:1px,color:#1F2937
    linkStyle default stroke:#6B7280,stroke-width:1.5px,color:#1F2937
```

创建顺序如上图，使用 Terraform 默认并发度。销毁时先删除 ECS，默认等待 120 秒供网卡释放，再删除安全组和网络；若仍有占用，核查云侧状态后继续销毁。

Open WebUI 账号、模型连接与模型服务资源不由 Terraform 管理。

### 3.2 工程结构

```text
.
├── modules/
│   ├── network/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── versions.tf
│   └── open_webui/
│       ├── main.tf
│       ├── variables.tf
│       ├── outputs.tf
│       ├── versions.tf
│       └── templates/
│           └── bootstrap.sh.tftpl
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
├── terraform.tfvars
├── ECS检查.sh
└── scripts/
    ├── check.sh
    └── verify.sh
```

`modules/network` 管理网络与安全组，`modules/open_webui` 管理 ECS 和首启安装；根模块传递参数并控制依赖。`terraform.tfvars` 为参数入口。首次初始化生成 `.terraform.lock.hcl`；云上 State 由平台管理，本地生产部署建议使用加密、按环境隔离的远端 State。

`scripts/check.sh` 用于 Terraform 格式、依赖和配置静态检查，会执行初始化；`scripts/verify.sh` 用于公网健康与匿名访问检查。`ECS检查.sh` 是在 ECS 上运行的只读状态检查工具，以下部署验证也提供可直接复制的命令。

要求 Terraform `>= 1.5.7`；Provider 固定为 `volcengine/volcenginecc = 0.0.77` 和 `hashicorp/time = 0.14.2`。跨变量关联约束通过 `lifecycle.precondition` 校验，兼容 Terraform 1.5.7。

### 3.3 核心代码示例

以下为现有实现节选，完整代码以对应文件为准。

**销毁等待与实例依赖（`main.tf`）：**

```hcl
resource "time_sleep" "wait_for_network_cleanup" {
  depends_on       = [module.network]
  destroy_duration = "${var.network_destroy_wait_seconds}s"
  # 完整资源还包含登录方式及购买周期的 precondition。
}

module "open_webui" {
  source     = "./modules/open_webui"
  depends_on = [time_sleep.wait_for_network_cleanup]
  # 其余参数由根模块传入。
}
```

**在线安装（`modules/open_webui/templates/bootstrap.sh.tftpl`）：**

```bash
INSTALL_DIR='/opt/open-webui'
python3 -m venv "$INSTALL_DIR/venv"
"$INSTALL_DIR/venv/bin/pip" install open-webui \
  -i https://mirrors.ivolces.com/pypi/simple/ \
  --trusted-host mirrors.ivolces.com
```

启动脚本创建 `openwebui` 服务用户和应用密钥，启用 systemd 自启动并检查 `/health`。数据目录为 `/var/lib/open-webui`，配置目录为 `/etc/open-webui`，安装日志为 `/var/log/open-webui-bootstrap.log`。Open WebUI 版本以实际安装结果为准。

## 4. 使用说明

本工程支持通过 InfraManager 在云上一键部署或下载模板在本地运行。推荐使用云上部署方式，无需自行准备 Terraform 运行环境，只需在平台填写参数即可完成资源创建和托管。

### 4.1 云上部署

InfraManager 是火山引擎提供的 Terraform 托管工作台，更多产品介绍参见 [InfraManager 产品介绍](https://docs.volcengine.com/docs/infrastructure-management/product-introduction?lang=zh)。

#### 4.1.1 准备权限

准备火山引擎账号、目标地域的资源配额，以及 Terraform 执行身份。执行身份需要对方案涉及的 VPC、子网、安全组、ECS、EIP、系统盘和网卡具备查询及所需的创建、修改、删除权限；启用密钥登录时，还需读取已有密钥对。按实际资源范围授予权限，不将模型 API Key 用作云资源凭证。

选择支持 cloud-init 的 Ubuntu 24.04 x86_64 镜像，确认目标可用区有对应实例规格和系统盘库存。建议从 2 vCPU / 4 GiB 或更高配置开始，容量根据并发用户和历史数据量调整。

#### 4.1.2 选择模板

打开 [InfraManager 控制台](https://console.volcengine.com/iac)，进入 **模板管理 > 公开模板**，搜索“一键部署 Open WebUI 个人 AI 站点”。

选择满足版本要求的 Terraform 和工程指定的 Provider。选择新建网络或复用网络，并准备管理员的公网出口 IP，用于设置访问白名单。

#### 4.1.3 创建资源栈

选择模板并点击 **创建资源栈**，根据实际需求填写资源栈信息和模板参数。创建并检查执行计划，确认变更符合预期后，点击 **执行部署**。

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
| `ssh_access_cidrs` | 额外的 SSH 来源；代码固定开启 SSH 并放行控制台私网 `100.64.0.0/10` | `[]` |
| `ecs_login_method` | 登录方式：`key_pair` 或 `password` | `password` |
| `ecs_password` | 初始 root 密码；密码模式必须提供非空值，与网站账号密码独立 | `null`（敏感） |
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

包年包月的 `Year` 会换算为月数；按量计费不发送订阅周期字段。

SSH 固定开启 TCP 22，并放行控制台来源 `100.64.0.0/10`；本地 SSH 来源填写在 `ssh_access_cidrs`，仅使用控制台时可保持 `[]`。网站来源单独填写在 `site_access_cidrs`，不能为空；全网访问需显式填 `["0.0.0.0/0"]`，首次管理员初始化前应保持受限。

密码登录必须填写 `ecs_password`；密钥登录填写已有的 `key_pair_name`，密码保持 `null`。平台部署在参数页填写，云 AK/SK 由平台注入。ECS 密码会进入 Plan/State；模型 API Key 仅在应用部署后配置。

#### 4.1.4 部署验证

在资源栈详情页查看部署状态为“成功”，再查看模板输出：

| 输出 | 用途 |
|---|---|
| `site_url` | 浏览器访问地址与公网健康检查地址 |
| `public_ip` | ECS 公网 IPv4，用于 SSH 和域名解析 |
| `instance_id` | 定位需要检查的 ECS |
| `vpc_id` | 核对 ECS 所属 VPC |
| `subnet_id` | 核对 ECS 所属子网 |
| `security_group_id` | 核对应用端口和 SSH 放行规则 |
| `ark_setup` | 方舟 Base URL 示例及接入提示，不含 API Key |

在 **云服务器 ECS → 实例** 中按 `instance_id` 找到实例，确认运行中，公网 IP、VPC、子网和安全组与输出一致。新建网络的资源栈包含 5 项，复用网络包含 3 项，其中 1 项为等待资源。

资源栈成功后，ECS 内还会自动安装 Open WebUI，按以下流程检查：

1. **查看安装进度。** 打开实例详情的 **云助手 → 执行命令**，以 root 执行：

```bash
sudo cloud-init status --long
sudo tail -n 50 /var/log/open-webui-bootstrap.log
```

`running` 或日志停在 `Installing collected packages` 表示仍在安装，可稍后重复检查；此时找不到服务也可能正常，不要重新执行安装脚本。通过 ECS Terminal 或 SSH 持续看日志时，使用下列命令，`Ctrl+C` 只停止查看：

```bash
sudo tail -f /var/log/open-webui-bootstrap.log
```

2. **确认应用就绪。** 安装结束后，在 ECS 上执行：

```bash
sudo systemctl status open-webui --no-pager
curl -i --connect-timeout 3 --max-time 10 http://127.0.0.1:8080/health
```

预期服务为 `active (running)`，健康接口返回 `HTTP 200` 和 `{"status":true}`。自定义端口时替换 `8080`。若 cloud-init 为 `error` 或服务为 `failed`，查看安装日志末尾及服务日志：

```bash
sudo journalctl -u open-webui -n 50 --no-pager
```

3. **打开网站并接入方舟。** 从 `site_access_cidrs` 允许的网络访问 `site_url`，按第 4.3 节开通模型并配置网站连接。本机健康但公网打不开时，先查实际访问出口是否在白名单中，再查应用端口和 EIP 绑定。

### 4.2 本地部署

您也可以下载本工程模板在本地运行，需要按照下述步骤操作。

#### 4.2.1 环境准备

**基础环境**：

安装 Terraform `>= 1.5.7`，下载完整模板，在 Bash 终端中进入工程根目录。终端需能访问 Provider 安装源；ECS 需能访问 Ubuntu 软件源、`mirrors.ivolces.com` 和目标模型 API。Provider 版本见第 3.2 节。

**服务与配额**：

在火山引擎控制台确认 ECS、VPC 和 EIP 服务可用，按第 4.1.1 节准备执行身份权限、配额、Ubuntu 镜像与规格库存。复用网络时核对 VPC、子网和可用区；密钥登录时先在 **云服务器 ECS → 密钥对** 创建或选择已有密钥对。使用方舟时，另按第 4.3.1 节开通具体模型并准备 API Key。

**凭证注入**（推荐环境变量，不要写入代码或 `tfvars`）：

```bash
export VOLCENGINE_ACCESS_KEY="your_access_key"
export VOLCENGINE_SECRET_KEY="your_secret_key"
export VOLCENGINE_REGION="cn-beijing"
```

替换云凭证占位值，在同一终端中执行后续 Terraform 命令。当前 Provider 显式使用 `region` 参数，实际部署地域由 `terraform.tfvars` 中的 `region` 决定，不能只改 `VOLCENGINE_REGION`。

**敏感业务变量**：`ecs_password` 是 ECS 初始 root 密码。参数文件保留 `ecs_password = null`，本地密码登录时将其替换为实际密码；平台部署在参数页填写。`null` 只是未填写的占位值，密码模式下会阻止 Plan。填写真实密码后不要公开提交；`sensitive` 隐藏终端显示，但密码仍进入 Plan/State。

**重点参数**：

参数默认值见第 4.1.3 节。`terraform.tfvars` 的案例选择新建网络、密码登录；部署前替换镜像占位值、网站来源和密码，并核对地域、可用区及规格。所有场景直接修改文件中的现有参数，避免重复定义。

#### 4.2.2 场景化部署示例

初始化与校验：

```bash
terraform init
terraform fmt -check -recursive
terraform validate
```

**场景一：新建网络，使用密钥登录。**

在 `terraform.tfvars` 中设置或更新：

```hcl
create_vpc       = true
ecs_login_method = "key_pair"
ecs_password     = null
key_pair_name    = "YOUR_EXISTING_KEY_PAIR"

# 文档示例地址，必须替换为管理员真实公网出口 IPv4。
site_access_cidrs = ["203.0.113.10/32"]
ssh_access_cidrs  = ["203.0.113.10/32"]
```

密钥对必须已在目标地域创建，并保管对应私钥；`ecs_password` 保持 `null`。

**场景二：使用密码登录。**

这是参数文件的默认场景。在 `terraform.tfvars` 中填写：

```hcl
ecs_login_method = "password"
ecs_password     = "<YOUR_ECS_PASSWORD>"
key_pair_name    = null
```

将占位值替换为实际密码：8–30 个允许的 ASCII 字符，至少包含大写、小写、数字、特殊字符中的三类，不能以 `/` 或 `$6$` 开头，允许字符见 `variables.tf`。后续 Plan 和 Destroy 保留同一密码。ECS 密码与网站账号密码独立。

**场景三：复用已有网络。**

在同一 `terraform.tfvars` 中修改：

```hcl
create_vpc         = false
existing_vpc_id    = "vpc-xxxxxxxx"
existing_subnet_id = "subnet-xxxxxxxx"
```

替换为同一地域、匹配可用区且具备公网连通能力的 VPC/子网组合。初始 Plan 应为 3 项。切回新建网络时删除两个已有 ID 或设为 `null`。已有部署切换 `create_vpc` 会改变受管网络并可能替换 ECS，应先备份并审查 Plan。

**执行部署：**

上述三个场景都使用以下命令。完成初始化、参数检查和登录凭据准备后，生成计划：

```bash
terraform plan -input=false -out=tfplan
```

查看 Plan 中的资源、访问网段和替换操作，确认后执行保存的计划。应用保存的 Plan 不会再次弹出确认：

```bash
terraform apply -input=false tfplan
terraform output -raw site_url
```

新建网络预期创建 5 项，复用网络预期创建 3 项；密码与密钥模式都只创建 1 台 ECS。保存的计划包含敏感数据，不要上传 State、Plan 或未脱敏 JSON。在本地选择对应的一条命令登录：

```bash
ssh -i /path/to/private-key root@ECS_PUBLIC_IP
ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no root@ECS_PUBLIC_IP
```

两条命令分别对应密钥和密码方式；替换私钥路径及公网 IP，并确认本地公网出口已加入 `ssh_access_cidrs`。也可以通过云助手执行检查命令。

#### 4.2.3 部署预期结果

新建网络创建 5 项、复用网络创建 3 项，构成见第 3.1 节。查看输出：

```bash
terraform output
```

输出含义见第 4.1.4 节。`site_url` 默认为 `http://ECS_PUBLIC_IP:8080`，`ECS_PUBLIC_IP` 为实际公网 IP。

`ark_setup` 根据 ECS 地域拼接示例地址；实际方舟接入地域应以模型服务为准，不要求与 ECS 地域相同。输出中不包含模型 API Key。

ECS 创建后还需完成在线安装，耗时取决于网络和软件包解析。打开网站后应先注册管理员，再配置 API 连接；部署成功不会自动产生可用模型。

#### 4.2.4 部署后验证

在本次部署的本地目录查看输出，并检查公网健康：

```bash
terraform output
SITE_URL="$(terraform output -raw site_url)"
curl -i --connect-timeout 3 --max-time 10 "$SITE_URL/health"
```

预期返回 `HTTP 200` 和 `{"status":true}`，本地访问出口需在 `site_access_cidrs` 中。应用尚未就绪时，按第 4.1.4 节进入 ECS 查看安装进度；就绪后打开 `site_url`，按第 4.3 节完成方舟接入。

如需自动检查健康与匿名访问，可在本地根目录运行：

```bash
bash scripts/verify.sh "$SITE_URL"
```

脚本依赖 Bash、curl、seq，只读检查，最长约 20 分钟；成功退出 `0`，失败退出非零，`Ctrl+C` 停止。

#### 4.2.5 销毁资源

销毁前将需要保留的数据备份到 ECS 之外。系统盘随实例删除，Open WebUI 账号、模型配置和聊天记录不能通过 Terraform 重建恢复。

确认已完成备份，在本次部署的工程目录和工作区中审核销毁计划，再执行销毁：

```bash
terraform plan -destroy
terraform destroy
```

确认待删除资源符合预期后输入 `yes`。密码模式应先按第 4.2.1 节提供原密码。云上部署在资源栈详情页执行销毁，不使用本地 State 操作云上资源栈。

如果子网或安全组仍被回收中的网卡占用，确认网卡解绑后重新执行销毁。完成后检查 Terraform State 和云控制台，确认本方案创建的资源已释放；复用的外部网络应保留。

### 4.3 开通方舟并配置网站

应用就绪后，先在方舟开通模型和创建 API Key，再到 Open WebUI 管理员面板配置连接。

#### 4.3.1 在方舟开通服务

1. 登录 [火山方舟控制台](https://console.volcengine.com/ark)，选择 **华北 2（北京）**。本文使用北京方舟地址；ECS 可以在其他地域。

2. 进入 **模型广场**，搜索 DeepSeek，打开目标模型并按提示开通，复制实际 **Model ID**。使用推理接入点时，到 **在线推理 → 推理接入点** 复制接入点 ID。

3. 进入 [API Key 管理](https://console.volcengine.com/ark/region:ark+cn-beijing/apiKey?apikey=%7B%7D)，创建 Key，确认项目和资源权限覆盖目标模型，复制 Key。若启用了 Key 的 IP 白名单，需放行 ECS 调用方舟的公网出口。

模型必须单独开通，API Key 的“全部资源”权限不能代替开通。

#### 4.3.2 在 Open WebUI 服务端配置连接

1. 打开 `site_url`，注册首个账号作为管理员，填写网站邮箱和密码；网站密码与 ECS 密码独立。

2. 进入 **管理员面板 → 设置 → 通用**，关闭 **允许新用户注册 / Enable New Sign Ups** 并保存。

3. 进入 **管理员面板 → 设置 → 连接**，添加 **OpenAI 兼容连接**，填写：

| 配置项 | 填写内容 |
|---|---|
| Base URL | `https://ark.cn-beijing.volces.com/api/v3` |
| API Key | 上一步在方舟创建的 Key |
| Model IDs / 模型 ID | 已开通的 Model ID 或接入点 ID，例如 `deepseek-v4-1-flash-261017`，以自己的账号开通情况为准 |

4. 启用并保存连接，禁用不使用的默认 `https://api.openai.com/v1` 连接。返回聊天页刷新模型列表，选择目标模型发送一条消息，确认得到回复；列表没有模型时，在连接的 **Model IDs** 中补填准确 ID。

API Key 只填写在管理员的服务端连接设置中，不写入 Terraform 参数或浏览器个人连接。使用其他方舟地域时，Base URL 应对应模型服务地域。按钮名称以实际安装版本为准。

若提示 `has not activated the model`，回方舟开通该精确模型或改用已开通的 ID；无需重建 ECS。

### 4.4 运行注意事项

- 账号和会话保存在 `/var/lib/open-webui`，配置保存在 `/etc/open-webui`；重启保留，销毁实例会删除，重要数据应提前备份到 ECS 之外。
- 当前仅提供 HTTP，正式公网使用前需配置证书、反向代理及受限 TCP 443。

## 5. 总结

本方案提供无需 GPU 的 Open WebUI 站点，Terraform 管理基础设施，管理员配置模型连接和用户。使用前完成安装检查、模型接入及登录验证；正式公网使用需补齐 HTTPS。

相关文档：

- [Open WebUI：连接 OpenAI 兼容服务](https://docs.openwebui.com/getting-started/quick-start/connect-a-provider/starting-with-openai-compatible/)：模型连接配置说明。
