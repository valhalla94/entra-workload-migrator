# entra-workload-migrator Usage Guide

## Table of Contents

1. [Overview](#overview)
2. [Architecture](#architecture)
3. [Prerequisites](#prerequisites)
4. [Quick Start](#quick-start)
5. [Module Reference](#module-reference)
   - [landing_zone](#landing_zone-module)
   - [entra_identity](#entra_identity-module)
   - [drift_detection](#drift_detection-module)
6. [Migration Agent](#migration-agent)
7. [Drift Detection Dashboard](#drift-detection-dashboard)
8. [Troubleshooting](#troubleshooting)

---

## Overview

`entra-workload-migrator` is a Terraform-driven tool for migrating on-premises Windows and Linux workloads to Azure. It automatically provisions Entra ID identities and Microsoft 365 integrations for migrated service accounts, and provides a drift detection dashboard to keep your infrastructure in sync.

---

## Architecture

```
+---------------------+       +------------------------+       +------------------------+
|  On-Premises Host   |       |   Migration Agent      |       |   Terraform Modules    |
|  (Windows / Linux)  +------>+   (Docker Container)   +------>+   landing_zone         |
|                     |       |   - inventory.py       |       |   entra_identity       |
|  Services, VMs,     |       |   - Generates TF plans |       |   drift_detection      |
|  Workloads          |       |                        |       |                        |
+---------------------+       +------------------------+       +----------+-------------+
                                                                          |
                                                                          v
                                                              +------------------------+
                                                              |   Azure Landing Zone   |
                                                              |   - Resource Groups    |
                                                              |   - VNets / Subnets    |
                                                              |   - Entra ID Roles     |
                                                              |   - M365 Licenses      |
                                                              +------------------------+
                                                                          |
                                                                          v
                                                              +------------------------+
                                                              |  Drift Detection       |
                                                              |  Dashboard             |
                                                              |  - State comparison    |
                                                              |  - Identity mismatch   |
                                                              |    flagging            |
                                                              +------------------------+
```

---

## Prerequisites

- **Terraform** >= 1.5.0
- **Docker** >= 24.0 (for running the migration agent)
- **Azure CLI** >= 2.50.0, authenticated to your target subscription
- **Python** >= 3.11 (if running inventory.py directly outside Docker)
- An Azure subscription with Owner or Contributor access
- Entra ID tenant with Global Administrator or Privileged Role Administrator rights
- Microsoft 365 licenses available for assignment

Install Python dependencies:

```bash
pip install -r requirements.txt
```

---

## Quick Start

### 1. Clone the repository

```bash
git clone https://github.com/your-org/entra-workload-migrator.git
cd entra-workload-migrator
```

### 2. Configure Azure credentials

```bash
az login
az account set --subscription "<YOUR_SUBSCRIPTION_ID>"
```

### 3. Run the migration agent to inventory on-premises resources

```bash
docker build -t entra-workload-migrator-agent ./agent

docker run --rm \
  -e AZURE_SUBSCRIPTION_ID="<YOUR_SUBSCRIPTION_ID>" \
  -e AZURE_TENANT_ID="<YOUR_TENANT_ID>" \
  -v $(pwd)/output:/output \
  entra-workload-migrator-agent \
  python inventory.py --output /output/terraform_plan
```

This produces a set of `.tf` files under `output/terraform_plan/` ready for review and application.

### 4. Review and apply the generated Terraform plan

```bash
cd output/terraform_plan
terraform init
terraform plan -out=migration.tfplan
terraform apply migration.tfplan
```

### 5. Launch the drift detection dashboard

After resources are provisioned, run drift detection to verify alignment:

```bash
cd modules/drift_detection
terraform init
terraform plan
```

Any drift between live Azure state and declared configuration will be reported in the plan output and flagged in the dashboard.

---

## Module Reference

### `landing_zone` Module

**Path:** `modules/landing_zone/`

Scaffolds an Azure landing zone including resource groups, virtual networks, subnets, and baseline RBAC assignments.

#### Inputs

| Variable | Type | Required | Description |
|---|---|---|---|
| `location` | `string` | Yes | Azure region for the landing zone (e.g. `eastus`) |
| `environment` | `string` | Yes | Deployment environment tag (`dev`, `staging`, `prod`) |
| `subscription_id` | `string` | Yes | Target Azure subscription ID |
| `resource_group_name` | `string` | Yes | Name of the primary resource group to create |
| `vnet_address_space` | `list(string)` | No | CIDR blocks for the virtual network. Default: `["10.0.0.0/16"]` |
| `tags` | `map(string)` | No | Additional resource tags |

#### Outputs

| Output | Description |
|---|---|
| `resource_group_id` | Resource ID of the created resource group |
| `vnet_id` | Resource ID of the provisioned virtual network |
| `subnet_ids` | Map of subnet names to their resource IDs |

#### Example Usage

```hcl
module "landing_zone" {
  source              = "./modules/landing_zone"
  location            = "eastus"
  environment         = "prod"
  subscription_id     = var.subscription_id
  resource_group_name = "rg-workload-migration-prod"
  vnet_address_space  = ["10.10.0.0/16"]
  tags = {
    project = "entra-workload-migrator"
    owner   = "platform-team"
  }
}
```

---

### `entra_identity` Module

**Path:** `modules/entra_identity/`

Provisions Entra ID service principals and user accounts for migrated workload service accounts, assigns Entra ID roles, and allocates Microsoft 365 licenses.

#### Inputs

| Variable | Type | Required | Description |
|---|---|---|---|
| `tenant_id` | `string` | Yes | Entra ID tenant ID |
| `service_accounts` | `list(object)` | Yes | List of service account definitions (see below) |
| `default_m365_license_sku` | `string` | No | Default M365 license SKU ID to assign. Default: `"O365_BUSINESS_ESSENTIALS"` |
| `entra_role_assignments` | `map(list(string))` | No | Map of principal display name to list of Entra ID role names |

**`service_accounts` object schema:**

```hcl
object({
  display_name  = string        # Display name for the service account
  username      = string        # UPN prefix (before @tenant.onmicrosoft.com)
  assign_roles  = list(string)  # Entra ID built-in role names to assign
  license_sku   = optional(string) # Override default M365 license SKU
})
```

#### Outputs

| Output | Description |
|---|---|
| `service_principal_ids` | Map of display name to service principal object ID |
| `user_object_ids` | Map of username to Entra ID user object ID |
| `assigned_licenses` | Map of username to assigned license SKU |

#### Example Usage

```hcl
module "entra_identity" {
  source    = "./modules/entra_identity"
  tenant_id = var.tenant_id

  service_accounts = [
    {
      display_name = "svc-webapp-prod"
      username     = "svc-webapp-prod"
      assign_roles = ["Reader", "Contributor"]
      license_sku  = "O365_BUSINESS_PREMIUM"
    },
    {
      display_name = "svc-database-prod"
      username     = "svc-database-prod"
      assign_roles = ["Reader"]
    }
  ]
}
```

---

### `drift_detection` Module

**Path:** `modules/drift_detection/`

Compares live Azure resource state against declared Terraform configurations and flags identity mismatches in Entra ID. Integrates with Azure Monitor and Log Analytics for dashboard visibility.

#### Inputs

| Variable | Type | Required | Description |
|---|---|---|---|
| `subscription_id` | `string` | Yes | Azure subscription to monitor |
| `tenant_id` | `string` | Yes | Entra ID tenant ID |
| `resource_group_name` | `string` | Yes | Resource group containing monitored resources |
| `log_analytics_workspace_id` | `string` | No | Log Analytics workspace for drift event ingestion |
| `alert_email` | `string` | No | Email address for drift alert notifications |
| `check_interval_minutes` | `number` | No | How often to poll for drift (minutes). Default: `15` |

#### Outputs

| Output | Description |
|---|---|
| `drift_report_storage_url` | URL to the Azure Storage blob containing the latest drift report |
| `dashboard_url` | Azure portal dashboard URL for drift visualization |
| `last_checked_timestamp` | ISO 8601 timestamp of the most recent drift check |

#### Example Usage

```hcl
module "drift_detection" {
  source                       = "./modules/drift_detection"
  subscription_id              = var.subscription_id
  tenant_id                    = var.tenant_id
  resource_group_name          = module.landing_zone.resource_group_id
  log_analytics_workspace_id   = var.log_analytics_workspace_id
  alert_email                  = "platform-alerts@your-org.com"
  check_interval_minutes       = 30
}
```

---

## Migration Agent

The migration agent is a Docker-based tool that inventories on-premises resources and produces ready-to-apply Terraform plans.

### Running the Agent

**On Linux:**

```bash
docker run --rm \
  -e AZURE_SUBSCRIPTION_ID="<SUB_ID>" \
  -e AZURE_TENANT_ID="<TENANT_ID>" \
  -e AZURE_CLIENT_ID="<CLIENT_ID>" \
  -e AZURE_CLIENT_SECRET="<CLIENT_SECRET>" \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v $(pwd)/output:/output \
  entra-workload-migrator-agent
```

**On Windows (PowerShell):**

```powershell
docker run --rm `
  -e AZURE_SUBSCRIPTION_ID="<SUB_ID>" `
  -e AZURE_TENANT_ID="<TENANT_ID>" `
  -e AZURE_CLIENT_ID="<CLIENT_ID>" `
  -e AZURE_CLIENT_SECRET="<CLIENT_SECRET>" `
  -v ${PWD}/output:/output `
  entra-workload-migrator-agent
```

### Agent Environment Variables

| Variable | Required | Description |
|---|---|---|
| `AZURE_SUBSCRIPTION_ID` | Yes | Target Azure subscription |
| `AZURE_TENANT_ID` | Yes | Entra ID tenant |
| `AZURE_CLIENT_ID` | Yes | Service principal client ID |
| `AZURE_CLIENT_SECRET` | Yes | Service principal client secret |
| `INVENTORY_OUTPUT_DIR` | No | Output directory for generated plans. Default: `/output` |
| `LOG_LEVEL` | No | Logging verbosity (`DEBUG`, `INFO`, `WARNING`). Default: `INFO` |

---

## Drift Detection Dashboard

After applying your Terraform configuration, the drift detection module provisions an Azure Monitor dashboard accessible via the Azure portal.

### Accessing the Dashboard

1. Navigate to the Azure portal: [https://portal.azure.com](https://portal.azure.com)
2. Go to **Dashboard** in the left navigation
3. Select the `entra-workload-migrator-drift` dashboard
4. The dashboard displays:
   - **Resource drift summary**: Resources that differ from declared state
   - **Identity mismatches**: Entra ID role assignments that deviate from configuration
   - **Last checked**: Timestamp of most recent state comparison
   - **Alert history**: Log of past drift events

### Interpreting Drift Reports

| Status | Meaning |
|---|---|
| `IN_SYNC` | Resource matches declared Terraform configuration |
| `DRIFTED` | Live state differs from declared state |
| `IDENTITY_MISMATCH` | Entra ID role or license assignment does not match configuration |
| `MISSING` | Resource exists in configuration but not in Azure |
| `ORPHANED` | Resource exists in Azure but not in configuration |

---

## Troubleshooting

### Authentication errors during `terraform apply`

Ensure your Azure CLI session is active and targeting the correct subscription:

```bash
az account show
az account set --subscription "<YOUR_SUBSCRIPTION_ID>"
```

### Migration agent cannot connect to on-premises hosts

- Verify network connectivity between the Docker host and on-premises systems
- Check firewall rules allow the agent to reach WMI (Windows) or SSH (Linux) endpoints
- Confirm service account credentials passed to the agent have sufficient read permissions

### Drift detection reports false positives

- Ensure your Terraform state file is up to date: `terraform refresh`
- Check that the `check_interval_minutes` is not set too low, which can cause transient API inconsistencies to appear as drift
- Review Log Analytics workspace for detailed event logs

### Entra ID role assignment failures

- Confirm the service principal used by Terraform has `Privileged Role Administrator` rights in Entra ID
- Verify the role names in `service_accounts[].assign_roles` match exact Entra ID built-in role display names

---

## Contributing

Please open a pull request or file an issue on GitHub. See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.
