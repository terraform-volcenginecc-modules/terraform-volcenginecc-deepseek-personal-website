# Deploy a Personal AI Site with Open WebUI

This Terraform solution deploys Open WebUI on Volcengine, providing a chat website for individuals or small teams using OpenAI-compatible model APIs. External services perform inference; ECS runs the web application without a GPU or local model weights. Administrators can connect Volcengine Ark or other OpenAI-compatible model services and switch between configured models.

[简体中文](README.zh-CN.md)

## 1. Business Background

A personal AI site provides one place to manage model connections, user accounts, and chat history. Open WebUI supplies the interface, the cloud server runs the website, and external model services provide inference. These components can be selected independently.

This solution supports personal AI assistants, small-team sharing, and conversations with multiple models:

- **One interface**: use a browser to chat with configured models.
- **Flexible connections**: start with OpenAI-compatible APIs supported by Open WebUI, without binding the site to one model vendor.
- **Lightweight deployment**: run on CPU ECS with Python venv and systemd, without pulling Docker images.
- **Persistent data**: keep accounts, connection settings, and chat history on the system volume across ECS reboots.
- **Reproducible infrastructure**: create and destroy networking, security groups, ECS, and its public IP through Terraform.

The site uses HTTP port `8080` by default. Limit security-group access to administrator or trusted-user CIDRs. HTTP does not encrypt login credentials or chat content; configure HTTPS for internet-facing use. Domains, certificates, reverse proxies, and high availability can be configured separately as needed.

## 2. Solution Overview

Terraform creates a normal VPC and subnet or references an existing network, then creates a security group and an ECS instance with an EIP. ECS uses Ubuntu 24.04, installs Open WebUI in a Python virtual environment from the Volcengine PyPI mirror, and runs it through systemd.

After deployment, the administrator creates the first Open WebUI account, disables open registration, and configures model Base URLs, API keys, and model IDs. Model API keys are entered only in the application administration interface, never in Terraform configuration, plans, state, bootstrap scripts, or deployment logs.

```mermaid
flowchart LR
    User["Administrator / trusted user browser"]
    Provider["External model service<br/>OpenAI-compatible API"]
    EIP["ECS EIP"]
    subgraph VPC["Normal VPC"]
        SG["Security group<br/>Trusted CIDRs"]
        subgraph ECS["CPU ECS · Ubuntu 24.04"]
            WebUI["Open WebUI<br/>Python venv + systemd"]
            Data[("System volume<br/>Accounts, settings, chat history")]
        end
    end
    User -->|"Restricted HTTP · default 8080"| EIP
    EIP --> SG
    SG --> WebUI
    WebUI -->|"HTTPS model requests"| Provider
    WebUI --> Data
```

Networking uses a normal VPC and ECS EIP: `support_ipv_4_gateway = false`. EIP provides public access. For reused networks, confirm the subnet's VPC, zone, and EIP internet connectivity.

Chat uses remote model APIs. The Ollama interface and document vector retrieval are disabled by default, so local inference and embedding model downloads are unnecessary. Configure retrieval and local model services separately if needed.

Costs primarily come from ECS, its system volume, EIP bandwidth or traffic, and external model API usage. Prices depend on region, specifications, billing method, and usage; consult each platform's current quotation. The current ECS configuration retains charges when stopped. Stopping the application or closing the website does not release infrastructure costs.

## 3. IaC Design

### 3.1 Resource Inventory

| Terraform resource | Purpose | Creation and destruction |
|---|---|---|
| `volcenginecc_vpc_vpc` | Normal VPC | Managed only when `create_vpc = true` |
| `volcenginecc_vpc_subnet` | ECS subnet | Managed only when `create_vpc = true` |
| `volcenginecc_vpc_security_group` | Application access, optional SSH, and outbound rules | Always created |
| `time_sleep.wait_for_network_cleanup` | Allow asynchronous ENI release after ECS deletion | No creation delay; default 120-second destroy delay, no cloud object |
| `volcenginecc_ecs_instance` | CPU instance, system volume, primary ENI, EIP, bootstrap, and Cloud Assistant | Always created; EIP and system volume are released with the instance |

An initial new-network plan contains **5 resources**; an existing-network plan contains **3 resources**. EIP, system volume, and primary ENI are nested within the ECS resource and do not add separate Terraform resources. Existing VPCs and subnets are referenced, never adopted or deleted.

```mermaid
flowchart LR
    VPC["VPC"] --> Subnet["Subnet"] --> SG["Security group"]
    SG --> Wait["time_sleep<br/>No creation delay"] --> ECS["ECS + EIP + system volume"]
```

Creation follows VPC → subnet → security group → wait resource → ECS with Terraform's default concurrency. Destruction reverses this order, waiting 120 seconds after ECS deletion before removing the security group and network. A fixed delay reduces ENI cleanup conflicts but does not guarantee completion; inspect cloud status before continuing a failed destroy.

Open WebUI accounts, model connections, and model service resources are not managed by Terraform.

### 3.2 Project Structure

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

Use `terraform.tfvars` for non-sensitive deployment inputs and environment variables for cloud credentials. The root module configures providers, and child modules declare dependencies. The cloud platform manages stack state; local deployments should use encrypted remote state isolated by environment.

Terraform `>= 1.5.7` is required. Providers are pinned to `volcengine/volcenginecc = 0.0.77` and `hashicorp/time = 0.14.2`. Cross-variable constraints use `lifecycle.precondition` rules compatible with Terraform 1.5.7.

### 3.3 Core Code Examples

These excerpts illustrate the existing implementation. Refer to the named files for complete code.

**Destroy delay and instance dependency (`main.tf`):**

```hcl
resource "time_sleep" "wait_for_network_cleanup" {
  depends_on       = [module.network]
  destroy_duration = "${var.network_destroy_wait_seconds}s"
  # The full resource also checks SSH, login mode, and subscription inputs.
}

module "open_webui" {
  source     = "./modules/open_webui"
  depends_on = [time_sleep.wait_for_network_cleanup]
  # Other inputs are passed from the root module.
}
```

**Choose one ECS login credential (`modules/open_webui/main.tf`):**

```hcl
password = var.ecs_login_method == "password" ? var.ecs_password : null

key_pair = var.ecs_login_method == "key_pair" && var.key_pair_name != null ? {
  key_pair_name = var.key_pair_name
} : null
```

**Online installation (`modules/open_webui/templates/bootstrap.sh.tftpl`):**

```bash
python3 -m venv "$INSTALL_DIR/venv"
"$INSTALL_DIR/venv/bin/pip" install open-webui \
  -i https://mirrors.ivolces.com/pypi/simple/ \
  --trusted-host mirrors.ivolces.com
```

Bootstrap also creates the unprivileged `openwebui` service account, generates `WEBUI_SECRET_KEY` on ECS, enables systemd startup, and checks `/health`. Application data lives in `/var/lib/open-webui`, configuration in `/etc/open-webui`, and initialization logs in `/var/log/open-webui-bootstrap.log`. Open WebUI is not version-pinned by the installation command; check the version actually installed.

## 4. Usage

### 4.1 Cloud Deployment

#### 4.1.1 Prepare Permissions

Prepare a Volcengine account, regional resource quotas, and a Terraform execution identity. It needs read access and the required create, update, and delete permissions for the VPC, subnet, security group, ECS, EIP, system volume, and ENI operations used by the solution. Key-pair login also requires access to the existing key pair. Scope permissions to the intended resources; model API keys are separate from cloud infrastructure credentials.

Select an Ubuntu 24.04 x86_64 image supporting cloud-init and confirm instance and disk availability in the target zone. Start with 2 vCPU / 4 GiB or more, adjusting capacity for concurrent users and stored data.

#### 4.1.2 Select the Template

Select this solution's Terraform template in Volcengine InfraManager, or import the project code to create a resource stack.

Use a supported Terraform version and the locked providers. Choose a new or existing network and obtain the administrator's public egress IP for the access allowlist.

#### 4.1.3 Create the Resource Stack

Set the following inputs for the target region and deployment requirements. Defaults are defined in `variables.tf`.

| Name | Description | Default |
|---|---|---|
| `region` | Volcengine region | Required |
| `zone_id` | ECS and subnet availability zone | Required |
| `image_id` | Ubuntu 24.04 x86_64 image with cloud-init | Required |
| `site_access_cidrs` | Application allowlist; use administrator public `/32` initially | Required |
| `name_prefix` | Resource name prefix | `deepseek-site` |
| `project_name` | Volcengine project | `default` |
| `create_vpc` | Create a VPC and subnet | `true` |
| `existing_vpc_id` | Reused VPC ID | `null` |
| `existing_subnet_id` | Reused subnet ID | `null` |
| `vpc_cidr` | New VPC CIDR | `192.168.0.0/16` |
| `subnet_cidr` | New subnet CIDR | `192.168.1.0/24` |
| `network_destroy_wait_seconds` | Non-negative integer cleanup delay after ECS deletion | `120` |
| `enable_ssh` | Open the SSH port | `false` |
| `ssh_access_cidrs` | SSH allowlist | `[]` |
| `ecs_login_method` | `key_pair` or `password` | `key_pair` |
| `ecs_password` | Initial root password; keep empty in published files and fill locally before deployment | `null` (sensitive) |
| `key_pair_name` | Existing ECS key pair in the target region | `null` |
| `instance_type` | ECS instance type | `ecs.g4i.large` |
| `instance_charge_type` | `PostPaid` or subscription `PrePaid` | `PostPaid` |
| `period_unit` | Subscription unit: `Month` or `Year` | `Month` |
| `period` | Subscription duration | `1` |
| `system_volume_type` | System volume type | `ESSD_FlexPL` |
| `system_volume_size_gib` | System volume size, at least 40 GiB | `40` |
| `eip_charge_type` | `PayByTraffic` or `PayByBandwidth` | `PayByTraffic` |
| `eip_bandwidth_mbps` | EIP bandwidth limit, 1–200 Mbps | `5` |
| `application_port` | Open WebUI TCP port | `8080` |
| `tags` | Additional tags | `{ Environment = "personal" }` |

Subscription `Year` inputs are converted to months for the locked Provider, which accepts `Month` only. For example, `period_unit = "Year"` with `period = 3` becomes 36 months. PostPaid does not pass subscription-only fields.

Set application and SSH allowlists before initial creation, preferably using the administrator's public IP with a `/32` mask. Do not open the application to all public addresses before registering the first administrator.

For password login, fill `ecs_password` in the local `terraform.tfvars` before deployment and keep it empty in the public template. Passwords enter Terraform plans and state; restrict access to the populated file, plans, and state, and do not commit actual passwords. Configure model API keys after application deployment.

#### 4.1.4 Verify Deployment

Wait for the stack operation to finish, read `site_url`, and check from a machine inside the allowlist:

```bash
./scripts/verify.sh 'http://ECS_PUBLIC_IP:8080'
```

Replace the public IP and port. The script checks `/health` and verifies that unauthenticated chat API access returns `401` or `403`. Application installation continues after ECS creation. Once health checks pass, configure a model and verify a conversation as described in 4.3.

### 4.2 Local Deployment

#### 4.2.1 Prepare the Environment

Install a supported Terraform version, enter the project directory in a Bash terminal, and prepare cloud credentials and `terraform.tfvars`. Configure the Volcengine Access Key and Secret Key through environment variables:

```bash
read -rsp 'Volcengine Access Key: ' VOLCENGINE_ACCESS_KEY
printf '\n'
read -rsp 'Volcengine Secret Key: ' VOLCENGINE_SECRET_KEY
printf '\n'
export VOLCENGINE_ACCESS_KEY VOLCENGINE_SECRET_KEY
```

Run subsequent Terraform commands in the same terminal. Keep cloud credentials and model API keys out of `.tf` and `.tfvars`, and do not commit populated ECS passwords.

Edit the supplied `terraform.tfvars` directly, setting region, zone, image, access CIDRs, instance type, and disk type. The image ID and application allowlist are empty by default. Fill in the actual image ID and administrator public `/32` before deployment; otherwise Plan is blocked. SSH is disabled by default. All scenarios update existing values in this same file; avoid duplicate variable definitions.

The supplied `terraform.tfvars` selects password login and includes `ecs_password = ""`. Fill the initial root password before running Terraform as described in the password scenario in 4.2.2.

Run `terraform init` for initial deployment or provider changes. Ensure the terminal can reach the required provider installation sources.

#### 4.2.2 Deployment Scenarios

**Scenario one: create a network and use key-pair login.**

Set or update these values in `terraform.tfvars`:

```hcl
create_vpc       = true
ecs_login_method = "key_pair"
ecs_password     = null
key_pair_name    = "YOUR_EXISTING_KEY_PAIR"
enable_ssh       = true

# Documentation address: replace with the administrator's real public egress IP.
site_access_cidrs = ["203.0.113.10/32"]
ssh_access_cidrs  = ["203.0.113.10/32"]
```

The key pair must exist in the target region; keep its private key locally. Clear the password environment variable:

```bash
unset TF_VAR_ecs_password
```

**Scenario two: use password login.**

Set `ecs_login_method = "password"`. For SSH, also set `enable_ssh = true` and restricted `ssh_access_cidrs`. The module sends only the password; an existing `key_pair_name` is not sent in password mode.

Fill `ecs_password` in the local `terraform.tfvars`. Passwords must contain 8–30 allowed ASCII characters, at least three of uppercase, lowercase, digits, and special characters, and must not start with `/` or `$6$`. See `variables.tf` for allowed characters. Empty passwords block Plan; published files must retain the empty placeholder.

To use an environment variable instead, first remove the `ecs_password` assignment from `terraform.tfvars`, then read the password. File assignments, including empty strings, override environment variables:

```bash
read -rsp 'ECS root password: ' TF_VAR_ecs_password
printf '\n'
export TF_VAR_ecs_password
```

Supply the same password for subsequent Plan/Apply operations in password mode. `sensitive` masks terminal output but does not remove passwords from populated tfvars, saved plans, or state. When using environment variables, run `unset TF_VAR_ecs_password` after the operation. ECS credentials and Open WebUI administrator accounts are separate.

**Scenario three: reuse an existing network.**

Update the same `terraform.tfvars`:

```hcl
create_vpc         = false
existing_vpc_id    = "vpc-xxxxxxxx"
existing_subnet_id = "subnet-xxxxxxxx"
```

Replace the IDs with a matching VPC/subnet in the target region and zone that supports internet access. The initial plan should contain 3 resources. Remove the existing IDs or set them to `null` when switching back to a new network.

**Run deployment:**

Review inputs and prepare the selected login credential, then run:

```bash
(
  set -e
  terraform init -input=false
  terraform fmt -check -recursive
  terraform validate
  terraform plan -input=false -out=tfplan
)
```

Review planned resources, access CIDRs, and replacements, then execute the saved plan. Applying a saved plan does not prompt for approval again:

```bash
(
  set -e
  terraform apply -input=false tfplan
  terraform output -raw site_url
)
```

For reviewed deployment inputs and automatic confirmation, use:

```bash
(
  set -e
  terraform init -input=false
  terraform apply -input=false -auto-approve
  terraform output -raw site_url
)
```

Do not upload state, saved plans, or unredacted JSON. When SSH is enabled, use the command corresponding to your login mode:

```bash
ssh -i /path/to/private-key root@ECS_PUBLIC_IP
ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no root@ECS_PUBLIC_IP
```

Replace the private-key path and public IP. `enable_ssh = false` closes security-group SSH ingress; Cloud Assistant remains available.

#### 4.2.3 Expected Results

| Output | Description |
|---|---|
| `site_url` | Open WebUI HTTP URL, normally `http://PUBLIC_IP:8080` |
| `public_ip` | ECS public IPv4 |
| `instance_id` | ECS instance ID |
| `vpc_id` | Created or reused VPC ID |
| `subnet_id` | Created or reused subnet ID |
| `security_group_id` | Security group created by this solution |
| `ark_setup` | Ark connection setup hint without sensitive information |

`ark_setup` constructs an example URL from the ECS region. Use the actual Ark model service region, which need not match ECS. No model API key is returned.

Online installation continues after instance creation and depends on network and package resolution. Register the administrator and configure an API connection after opening the site; deployment does not automatically supply usable models.

#### 4.2.4 Verify After Deployment

Run static checks and public application checks:

```bash
./scripts/check.sh
./scripts/verify.sh
```

A minimal check from the actual access machine uses bounded timeouts:

```bash
SITE_URL="$(terraform output -raw site_url)"
curl -i --connect-timeout 3 --max-time 10 "$SITE_URL/health"
```

Expect `HTTP 200` and `{"status":true}`. A localhost health check does not prove public access, login, or a successful model conversation.

Follow the lifecycle sequence: create → two unchanged plans → apply an in-place modification → business regression → two more unchanged plans. Check each plan with:

```bash
terraform plan -input=false -detailed-exitcode
```

Exit code `0` means no changes, `2` means changes, and `1` means error. A security-group allowlist change can verify in-place updates. With the locked Provider, changing the ECS-nested EIP bandwidth may replace ECS; do not treat bandwidth changes as supported in-place updates. Review replacements and back up data first.

After basic checks, verify administrator login, model chat, and the selected ECS login method. For reboot recovery, save data and follow the checks in 4.4.

#### 4.2.5 Destroy Resources

Back up required data outside ECS before destruction. The system volume is deleted with the instance; Terraform cannot reconstruct Open WebUI accounts, model settings, or chat history.

After completing backups, destroy resources with:

```bash
(
  set -e
  terraform destroy -input=false -auto-approve
)
```

Remove `-auto-approve` for manual confirmation. In password mode, first supply the original password as in 4.2.2. For cloud deployments, destroy through the resource stack.

If a subnet or security group remains occupied by a reclaiming ENI, confirm detachment before retrying destruction. Check Terraform state and the cloud console to confirm resources created by this solution have been released. Reused external networks should remain.

### 4.3 API Connections and Multiple Users

1. Open `site_url` from an allowed address, register the first account, and confirm its administrator role.
2. Confirm open registration is disabled in administration settings; disable it immediately if still enabled.
3. Open **Admin Panel → Settings → Connections**, add an **OpenAI-compatible connection**, and enter the model service Base URL and API key.
4. Disable or delete unused or unreachable connections. If unused, remove or disable the default `https://api.openai.com/v1` connection to avoid timeout delays during model-list refreshes.
5. Fetch the model list. If the provider does not expose compatible `/models`, enter its required model IDs manually using the installed Open WebUI version's interface.
6. Save and reopen connection settings to verify enabled connections. Select a model, complete a real conversation, and confirm the request and usage on the model service side.

Example connection values follow. Model IDs must match models or endpoints enabled for your account.

| Model service | Example OpenAI-compatible Base URL | Notes |
|---|---|---|
| Volcengine Ark | `https://ark.cn-beijing.volces.com/api/v3` | Use the actual model service region and enabled model / endpoint ID |
| DeepSeek | `https://api.deepseek.com/v1` | Use that service's API key and supported model ID |
| Other compatible services | Provider-supplied compatible Base URL | Check authentication, model discovery, streaming, and network access |

Follow the model service's official documentation and confirm compatibility with the installed Open WebUI version.

**Ark connection check:** in **Admin Panel → Settings → Connections**, disable or delete the default `https://api.openai.com/v1` connection and keep only Ark enabled. Enter the Ark Base URL, API key, and model ID; save and reopen settings to confirm. Refresh the model list, complete a streamed conversation, and check for default OpenAI connection errors in the logs. Disabling unused connections avoids waiting for unreachable endpoints during model discovery and chat.

Create additional ordinary users manually in **Admin Panel → Users** instead of reopening public registration. Configure available models and permissions as needed, then verify login, model selection, and chat using an ordinary account. Users can switch between configured models in chat; upstream API quotas and costs remain the site administrator's responsibility.

The Ollama interface is disabled by default. Other Open WebUI backends require separately provisioned, reachable services and application configuration; this Terraform project does not create them. Application API authentication and paths depend on the installed version.

### 4.4 Data Backup and Operational Checks

Use Cloud Assistant or restricted SSH to inspect ECS:

```bash
sudo systemctl status open-webui --no-pager -l
sudo journalctl -u open-webui -n 100 --no-pager
sudo tail -n 200 /var/log/open-webui-bootstrap.log
curl -i --connect-timeout 3 --max-time 10 http://127.0.0.1:8080/health
```

Adjust the port if customized. If localhost is healthy but public access fails, check the security-group allowlist and actual egress IP. For slow model lists or chats, inspect enabled connections and upstream connectivity alongside service logs. An accepted chat request does not prove a model response; check the completed response and provider-side request records.

**Consistent backup:** briefly stop the service, archive data and configuration to a root-readable file, then start the service:

```bash
(
  set -e
  sudo systemctl stop open-webui
  trap 'sudo systemctl start open-webui' EXIT
  backup_file="/var/tmp/open-webui-backup-$(date +%Y%m%d-%H%M%S).tar.gz"
  sudo install -m 0600 /dev/null "$backup_file"
  sudo tar -czf "$backup_file" -C / var/lib/open-webui etc/open-webui
  printf 'Backup file: %s\n' "$backup_file"
)
```

Backups may contain user data, model API keys, and application secrets. Transfer them securely outside ECS, restrict access, and record the Open WebUI version. A backup stored only on the system volume cannot survive instance destruction. This solution does not create backup storage automatically.

To restore, prepare a compatible Open WebUI version, stop the service, restore the original directories, check `openwebui` data ownership, configuration permissions, and port settings, then start the service. Verify administrator login, history, and a real conversation; `/health` alone is insufficient.

systemd is configured to start on boot. To test recovery, save business records, reboot ECS, and recheck public health, login, history, and model chat. Updating the bootstrap template does not automatically rerun cloud-init on an existing ECS instance. Back up data and review an explicit instance-replacement plan before adopting new initialization behavior.

## 5. Summary

This solution uses Volcengine ECS and Terraform to deploy a personal Open WebUI AI site with model API connections, user management, and a unified chat interface. Start with one CPU ECS and configure HTTPS, retrieval, high availability, and automated backups as needed.

Related documentation:

- [Open WebUI: connect an OpenAI-compatible provider](https://docs.openwebui.com/getting-started/quick-start/connect-a-provider/starting-with-openai-compatible/): model connection instructions.
