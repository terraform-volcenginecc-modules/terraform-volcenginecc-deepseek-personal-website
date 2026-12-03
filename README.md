# Deploy a Personal AI Site with Open WebUI

This Terraform solution deploys an Open WebUI chat website on Volcengine ECS for individuals or small teams. Administrators can connect Ark or other OpenAI-compatible model services. Inference runs remotely, so ECS needs no GPU.

## 1. Business Background

Open WebUI brings model connections, user accounts, and chat history into one website, addressing these problems:

- **Scattered interfaces**: model services have separate interfaces; Open WebUI brings configured models into one chat interface.
- **Repeated integration**: services use different URLs and credentials; administrators manage OpenAI-compatible connections centrally, and users switch models as needed.
- **Deployment prerequisites**: this solution runs on CPU ECS with Python venv and systemd, without requiring a GPU or Docker image downloads.
- **Data retention**: accounts, connection settings, and chat history stay on the system volume across ECS reboots.
- **Environment reproducibility**: Terraform manages networking, security groups, ECS, and its public IP for creation and destruction.

## 2. Solution Overview

Terraform creates a normal VPC and subnet or references an existing network, then creates a security group and an ECS instance with an EIP. ECS uses Ubuntu 24.04, installs Open WebUI in a Python virtual environment from the Volcengine PyPI mirror, and runs it through systemd.

After deployment, create the administrator, disable open registration, and enter the model service's Base URL, API key, and model ID. Configure model API keys only on the Open WebUI server.

```mermaid
flowchart LR
    User["Administrator / trusted user browser"]:::main
    Provider["External model service<br/>HTTPS · OpenAI-compatible API"]:::main
    EIP["ECS EIP<br/>Website default: HTTP 8080"]:::main
    subgraph VPC["Normal VPC / subnet"]
        SG["Security group<br/>Website sources / SSH"]:::main
        subgraph ECS["CPU ECS · Ubuntu 24.04"]
            WebUI["Open WebUI<br/>Python venv + systemd"]:::main
            Data[("System volume<br/>Accounts, settings, chat history")]:::main
            Setup["Post-deployment setup<br/>Create admin and disable signup<br/>Set model API key on the server"]:::note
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

The ECS EIP provides public access, and the normal VPC uses `support_ipv_4_gateway = false`. The site defaults to HTTP `8080`; restrict access sources and configure HTTPS before public use, as described in Section 4.4.

Ollama and document vector retrieval are disabled by default, so no local model downloads are needed.

Costs include ECS, its system volume, EIP, and model calls; consult platform pricing. The current configuration retains charges when stopped. Destroy resources to release them.

## 3. IaC Design

### 3.1 Resource Inventory

| Terraform Resource | Purpose | Creation and destruction |
|---|---|---|
| `volcenginecc_vpc_vpc` | Normal VPC | Managed only when `create_vpc = true` |
| `volcenginecc_vpc_subnet` | ECS subnet | Managed only when `create_vpc = true` |
| `volcenginecc_vpc_security_group` | Application and always-enabled SSH ingress rules | Always created; outbound rules are not explicitly configured in code |
| `time_sleep` (`wait_for_network_cleanup`) | Allow asynchronous ENI release after ECS deletion | No creation delay; default 120-second destroy delay, no cloud object |
| `volcenginecc_ecs_instance` | CPU instance, system volume, primary ENI, EIP, bootstrap, and Cloud Assistant | Always created; EIP and system volume are released with the instance |

An initial new-network plan contains **5 resources** (4 cloud resources and 1 wait resource); an existing-network plan contains **3 resources** (2 cloud resources and 1 wait resource). EIP, system volume, and primary ENI are nested within the ECS resource and do not add separate Terraform resources. Existing VPCs and subnets are referenced, never adopted or deleted. This project has no data sources.

```mermaid
flowchart LR
    VPC["VPC"]:::main --> Subnet["Subnet"]:::main --> SG["Security group"]:::main
    SG --> Wait["time_sleep<br/>No creation delay<br/>Default destroy delay: 120 seconds"]:::note --> ECS["ECS + EIP + system volume"]:::main

    classDef main fill:#EAF4FF,stroke:#5B8FF9,stroke-width:1px,color:#1F2937
    classDef note fill:#FFFDE7,stroke:#FBC02D,stroke-width:1px,color:#1F2937
    linkStyle default stroke:#6B7280,stroke-width:1.5px,color:#1F2937
```

Creation follows the diagram using Terraform's default concurrency. Destruction removes ECS first, waits 120 seconds by default for ENI release, then removes the security group and network. If resources remain occupied, inspect cloud status before continuing destruction.

Open WebUI accounts, model connections, and model service resources are not managed by Terraform.

### 3.2 Project Structure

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

`modules/network` manages networking and security groups; `modules/open_webui` manages ECS and first-boot installation. The root module passes inputs and controls dependencies. Enter parameters in `terraform.tfvars`. Initialization generates `.terraform.lock.hcl`. The platform manages cloud stack state; local production deployments should use encrypted remote state isolated by environment.

`scripts/check.sh` checks Terraform formatting, dependencies, and configuration and runs initialization. `scripts/verify.sh` checks public health and anonymous access. `ECS检查.sh` is a read-only status helper for execution on ECS; the deployment instructions below also provide commands you can copy directly.

Terraform `>= 1.5.7` is required. Providers are pinned to `volcengine/volcenginecc = 0.0.77` and `hashicorp/time = 0.14.2`. Cross-variable constraints use `lifecycle.precondition` rules compatible with Terraform 1.5.7.

### 3.3 Key Code Examples

These excerpts illustrate the existing implementation. Refer to the named files for complete code.

**Destroy delay and instance dependency (`main.tf`):**

```hcl
resource "time_sleep" "wait_for_network_cleanup" {
  depends_on       = [module.network]
  destroy_duration = "${var.network_destroy_wait_seconds}s"
  # The full resource also checks login mode and subscription inputs.
}

module "open_webui" {
  source     = "./modules/open_webui"
  depends_on = [time_sleep.wait_for_network_cleanup]
  # Other inputs are passed from the root module.
}
```

**Online installation (`modules/open_webui/templates/bootstrap.sh.tftpl`):**

```bash
INSTALL_DIR='/opt/open-webui'
python3 -m venv "$INSTALL_DIR/venv"
"$INSTALL_DIR/venv/bin/pip" install open-webui \
  -i https://mirrors.ivolces.com/pypi/simple/ \
  --trusted-host mirrors.ivolces.com
```

Bootstrap creates the `openwebui` service account and application secret, enables systemd startup, and checks `/health`. Data lives in `/var/lib/open-webui`, configuration in `/etc/open-webui`, and installation logs in `/var/log/open-webui-bootstrap.log`. The Open WebUI version depends on the installation result.

## 4. Usage

This project supports cloud deployment through InfraManager or local deployment using the downloaded template. Cloud deployment is recommended: you do not need to prepare a Terraform runtime, and you can create and manage resources by entering parameters in the platform.

### 4.1 Cloud Deployment

InfraManager is Volcengine's managed Terraform workspace. For more information, see the [InfraManager product introduction](https://docs.volcengine.com/docs/infrastructure-management/product-introduction?lang=zh).

#### 4.1.1 Prepare Permissions

Prepare a Volcengine account, regional resource quotas, and a Terraform execution identity. It needs read access and the required create, update, and delete permissions for the VPC, subnet, security group, ECS, EIP, system volume, and ENI operations used by the solution. Key-pair login also requires access to the existing key pair. Scope permissions to the intended resources; model API keys are separate from cloud infrastructure credentials.

Select an Ubuntu 24.04 x86_64 image supporting cloud-init and confirm instance and disk availability in the target zone. Start with 2 vCPU / 4 GiB or more, adjusting capacity for concurrent users and stored data.

#### 4.1.2 Select the Template

Open the [InfraManager console](https://console.volcengine.com/iac), go to **Template Management > Public Templates**, and search for “一键部署 Open WebUI 个人 AI 站点”.

Use a supported Terraform version and the providers specified by the project. Choose a new or existing network and obtain the administrator's public egress IP for the access allowlist.

#### 4.1.3 Create a Stack

Select the template and click **Create Stack**. Enter the stack information and template parameters for your requirements. Create and review the execution plan, then click **Deploy** after confirming the changes are as expected.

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
| `ssh_access_cidrs` | Additional SSH sources; code always enables SSH and allows the ECS Terminal private source `100.64.0.0/10` | `[]` |
| `ecs_login_method` | `key_pair` or `password` | `password` |
| `ecs_password` | Initial root password; required and nonempty in password mode, separate from the website password | `null` (sensitive) |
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

Subscription `Year` inputs are converted to months. PostPaid does not send subscription period fields.

SSH always enables TCP 22 and allows the console source `100.64.0.0/10`. Add local SSH sources in `ssh_access_cidrs`, or keep `[]` for console-only access. Set website sources separately in `site_access_cidrs`; it cannot be empty. All IPv4 access requires `["0.0.0.0/0"]`; keep access restricted until the administrator is initialized.

Password login requires `ecs_password`. Key-pair login requires an existing `key_pair_name` with the password set to `null`. For platform deployments, enter these on the parameter page; the platform injects cloud AK/SK. ECS passwords enter plans and state. Configure model API keys only after application deployment.

#### 4.1.4 Verify the Deployment

Confirm that the deployment status is successful on the stack details page, then review the template outputs:

| Output | Purpose |
|---|---|
| `site_url` | Browser URL and public health-check address |
| `public_ip` | ECS public IPv4 for SSH and domain resolution |
| `instance_id` | Locate the ECS instance to inspect |
| `vpc_id` | Check the instance's VPC |
| `subnet_id` | Check the instance's subnet |
| `security_group_id` | Check application-port and SSH access rules |
| `ark_setup` | Example Ark Base URL and setup hint, without an API key |

In **ECS → Instances**, locate `instance_id` and confirm it is running, with the public IP, VPC, subnet, and security group shown in the outputs. A new-network stack contains 5 entries and a reused-network stack contains 3, including 1 wait resource.

After the stack succeeds, Open WebUI installs automatically on ECS. Check it as follows:

1. **View installation progress.** Open **Cloud Assistant → Execute Command** from the instance details and run as root:

```bash
sudo cloud-init status --long
sudo tail -n 50 /var/log/open-webui-bootstrap.log
```

`running` or `Installing collected packages` means installation is still in progress; check again later. A missing service may be normal at this stage. Do not rerun the installation script. To follow logs in ECS Terminal or SSH, use this command; `Ctrl+C` only stops viewing:

```bash
sudo tail -f /var/log/open-webui-bootstrap.log
```

2. **Confirm application readiness.** After installation, run on ECS:

```bash
sudo systemctl status open-webui --no-pager
curl -i --connect-timeout 3 --max-time 10 http://127.0.0.1:8080/health
```

Expect the service to be `active (running)` and health to return `HTTP 200` with `{"status":true}`. Replace `8080` if you use a custom port. If cloud-init is `error` or the service is `failed`, inspect the end of the installation log and the service log:

```bash
sudo journalctl -u open-webui -n 50 --no-pager
```

3. **Open the website and connect Ark.** Access `site_url` from a network allowed by `site_access_cidrs`, then activate a model and configure the website connection in Section 4.3. If local health works but public access fails, first check the actual access egress against the allowlist, then the application port and EIP attachment.

### 4.2 Local Deployment

You can also download and run the template locally by following the steps below.

#### 4.2.1 Prepare the Environment

**Base environment**:

Install Terraform `>= 1.5.7`, download the complete template, and enter its root directory in a Bash terminal. The terminal must reach provider installation sources. ECS must reach Ubuntu package sources, `mirrors.ivolces.com`, and the target model API. See Section 3.2 for provider versions.

**Services and quotas**:

Confirm ECS, VPC, and EIP services are available in the Volcengine console. Prepare execution permissions, quotas, an Ubuntu image, and available instance capacity as described in Section 4.1.1. When reusing networking, check the VPC, subnet, and zone. For key-pair login, create or select a key pair in **ECS → Key Pairs** first. For Ark, activate the exact model and prepare an API key as described in Section 4.3.1.

**Credential injection** (environment variables are recommended; do not store credentials in code or `tfvars`):

```bash
export VOLCENGINE_ACCESS_KEY="your_access_key"
export VOLCENGINE_SECRET_KEY="your_secret_key"
export VOLCENGINE_REGION="cn-beijing"
```

Replace the cloud credential placeholders and run subsequent Terraform commands in the same terminal. The provider explicitly uses the `region` input, so the deployment region is determined by `region` in `terraform.tfvars`; changing only `VOLCENGINE_REGION` is insufficient.

**Sensitive business variables**: `ecs_password` is the initial ECS root password. The parameter file includes `ecs_password = null`; replace it with the actual password for local password login, or enter the password on the platform parameter page. `null` means it has not been supplied and blocks Plan in password mode. Do not publish the file after adding a real password. `sensitive` masks terminal output, but the password still enters plans and state.

**Key parameters**:

See Section 4.1.3 for variable defaults. The `terraform.tfvars` example selects a new network and password login. Before deployment, replace the image placeholder, website sources, and password, and check the region, zone, and specifications. Update existing parameters in the file for each scenario, avoiding duplicate definitions.

#### 4.2.2 Scenario-based Deployment Examples

Initialize and validate:

```bash
terraform init
terraform fmt -check -recursive
terraform validate
```

**Scenario one: create a network and use key-pair login.**

Set or update these values in `terraform.tfvars`:

```hcl
create_vpc       = true
ecs_login_method = "key_pair"
ecs_password     = null
key_pair_name    = "YOUR_EXISTING_KEY_PAIR"

# Documentation address: replace with the administrator's real public egress IP.
site_access_cidrs = ["203.0.113.10/32"]
ssh_access_cidrs  = ["203.0.113.10/32"]
```

The key pair must exist in the target region; keep its private key locally and leave `ecs_password` as `null`.

**Scenario two: use password login.**

This is the parameter file's default scenario. Enter these values in `terraform.tfvars`:

```hcl
ecs_login_method = "password"
ecs_password     = "<YOUR_ECS_PASSWORD>"
key_pair_name    = null
```

Replace the placeholder with a real password: 8–30 allowed ASCII characters, at least three of uppercase, lowercase, digits, and special characters, and no leading `/` or `$6$`. See `variables.tf` for allowed characters. Keep the same password for later Plan and Destroy commands. The ECS password is separate from the website account password.

**Scenario three: reuse an existing network.**

Update the same `terraform.tfvars`:

```hcl
create_vpc         = false
existing_vpc_id    = "vpc-xxxxxxxx"
existing_subnet_id = "subnet-xxxxxxxx"
```

Replace the IDs with a matching VPC/subnet in the target region and zone that supports internet access. The initial plan should contain 3 resources. Remove the existing IDs or set them to `null` when switching back to a new network. Switching `create_vpc` in an existing deployment changes managed networking and may replace ECS; back up data and review the plan first.

**Run deployment:**

All three scenarios use the following commands. After initialization, input review, and credential preparation, generate a plan:

```bash
terraform plan -input=false -out=tfplan
```

Review planned resources, access CIDRs, and replacements, then execute the saved plan. Applying a saved plan does not prompt for approval again:

```bash
terraform apply -input=false tfplan
terraform output -raw site_url
```

A new network initially creates 5 resources; a reused network creates 3. Both password and key-pair modes create only 1 ECS instance. Saved plans contain sensitive data; do not upload state, plans, or unredacted JSON. Choose the corresponding command on your local computer:

```bash
ssh -i /path/to/private-key root@ECS_PUBLIC_IP
ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no root@ECS_PUBLIC_IP
```

Replace the private-key path and public IP, and confirm your public egress IP is in `ssh_access_cidrs`. You can also run inspection commands through Cloud Assistant.

#### 4.2.3 Expected Deployment Results

A new network creates 5 resources and a reused network creates 3; see Section 3.1 for their composition. View outputs with:

```bash
terraform output
```

See Section 4.1.4 for output meanings. `site_url` defaults to `http://ECS_PUBLIC_IP:8080`, where `ECS_PUBLIC_IP` is the actual public IP.

`ark_setup` constructs an example URL from the ECS region. Use the actual Ark model service region, which need not match ECS. No model API key is returned.

Online installation continues after instance creation and depends on network and package resolution. Register the administrator and configure an API connection after opening the site; deployment does not automatically supply usable models.

#### 4.2.4 Post-deployment Verification

View outputs and check public health from the local deployment directory:

```bash
terraform output
SITE_URL="$(terraform output -raw site_url)"
curl -i --connect-timeout 3 --max-time 10 "$SITE_URL/health"
```

Expect `HTTP 200` with `{"status":true}`; the local access egress must be in `site_access_cidrs`. If the application is not ready, inspect installation progress on ECS as described in Section 4.1.4. Once ready, open `site_url` and connect Ark using Section 4.3.

For automated health and anonymous-access checks, run from the local root:

```bash
bash scripts/verify.sh "$SITE_URL"
```

The script requires Bash, curl, and seq, performs read-only checks, and takes up to about 20 minutes. Success exits `0`, failure exits nonzero, and `Ctrl+C` stops it.

#### 4.2.5 Destroy Resources

Back up required data outside ECS before destruction. The system volume is deleted with the instance; Terraform cannot reconstruct Open WebUI accounts, model settings, or chat history.

After completing backups, review the destruction plan and then destroy resources from this deployment's project directory and workspace:

```bash
terraform plan -destroy
terraform destroy
```

Enter `yes` after confirming the deletion inventory. In password mode, first supply the original password as in Section 4.2.1. For cloud deployments, destroy through the stack details page; do not use local state to operate the cloud stack.

If a subnet or security group remains occupied by a reclaiming ENI, confirm detachment before retrying destruction. Check Terraform state and the cloud console to confirm resources created by this solution have been released. Reused external networks should remain.

### 4.3 Activate Ark and Configure the Website

Once the application is ready, activate a model and create an API key in Ark, then configure the connection in the Open WebUI Admin Panel.

#### 4.3.1 Activate the Service in Ark

1. Sign in to the [Volcengine Ark console](https://console.volcengine.com/ark) and select **North China 2 (Beijing)**. This guide uses the Beijing Ark URL; ECS may run in another region.

2. Open **Model Square**, search for DeepSeek, open the target model, activate it as prompted, and copy the actual **Model ID**. For an inference endpoint, copy its ID from **Online Inference → Inference Endpoints**.

3. Open [API Key Management](https://console.volcengine.com/ark/region:ark+cn-beijing/apiKey?apikey=%7B%7D), create a key, confirm that its project and resource permissions cover the target model, and copy it. If the key has an IP allowlist, allow the public egress used by ECS to call Ark.

Activate the model separately; an API key's “all resources” permission does not replace activation.

#### 4.3.2 Configure the Server Connection in Open WebUI

1. Open `site_url` and register the first account as administrator, using a website email and password. The website password is separate from the ECS password.

2. Open **Admin Panel → Settings → General**, disable **Enable New Sign Ups**, and save.

3. Open **Admin Panel → Settings → Connections**, add an **OpenAI-compatible connection**, and enter:

| Setting | Value |
|---|---|
| Base URL | `https://ark.cn-beijing.volces.com/api/v3` |
| API Key | The key created in Ark above |
| Model IDs | Activated Model ID or endpoint ID, such as `deepseek-v4-1-flash-261017`, depending on your account's activation |

4. Enable and save the connection, and disable the unused default `https://api.openai.com/v1` connection. Return to chat, refresh the model list, select the target model, and send a message to confirm a reply. If the model is missing, enter its exact ID in the connection's **Model IDs** field.

Enter the API key only in administrator server-side connection settings, never in Terraform parameters or browser-side personal connections. For another Ark region, use the Base URL matching the model service region. Button names depend on the installed version.

If the response says `has not activated the model`, activate that exact model in Ark or use an activated ID; ECS does not need recreation.

### 4.4 Operational Notes

- Accounts and chats live in `/var/lib/open-webui`, and configuration in `/etc/open-webui`. Reboots retain them, but instance destruction deletes them. Back up important data outside ECS first.
- The template currently provides HTTP only; public production use requires a certificate, reverse proxy, and restricted TCP 443.

## 5. Summary

This solution provides an Open WebUI site without a GPU. Terraform manages infrastructure, and administrators configure models and users. Complete installation checks, model integration, and login verification before use; public use also requires HTTPS.

Related documentation:

- [Open WebUI: connect an OpenAI-compatible provider](https://docs.openwebui.com/getting-started/quick-start/connect-a-provider/starting-with-openai-compatible/): model connection instructions.
