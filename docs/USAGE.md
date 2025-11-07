# entra-workload-migrator Usage Guide

## Overview

This guide walks through the end-to-end process of migrating on-premises workloads to Azure using the `entra-workload-migrator` toolchain. The migration process involves three main phases:

1. **Inventory** – Run the Docker-based agent on source hosts to discover workloads.
2. **Plan** – Review auto-generated Terraform plans for Azure landing zones and Entra ID identities.
3. **Apply** – Execute the Terraform plans and validate drift via the dashboard.

---

## Prerequisites

- Terraform >= 1.5.0
- Docker >= 24.0
- Azure CLI >= 2.50.0 (authenticated via `az login`)
- An Azure subscription with Owner or Contributor + User Access Administrator roles
- Microsoft 365 tenant with license assignment permissions
- Python 3.11+ (for local agent runs without Docker)

---

## Step 1: Configure Your Environment

Copy the example variables file and fill in your environment details:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Key variables to set in `terraform.tfvars`:

```hcl
subscription_id       = "<your-azure-subscription-id>"
tenant_id             = "<your-entra-tenant-id>"
environment           = "prod"         # dev | staging | prod
location              = "eastus2"
m365_license_sku      = "SPE_E3"       # Microsoft 365 E3
drift_check_interval  = 300            # seconds
```

---

## Step 2: Run the Inventory Agent

### On Linux hosts

```bash
docker run --rm \
  -v /etc:/host/etc:ro \
  -v /proc:/host/proc:ro \
  -v $(pwd)/output:/output \
  -e TARGET_ENV=prod \
  entra-workload-migrator-agent:latest \
  --mode inventory --output /output/inventory.json
```

### On Windows hosts (PowerShell)

```powershell
docker run --rm `
  -v C:\Windows\System32:/host/system32:ro `
  -v $PWD\output:/output `
  -e TARGET_ENV=prod `
  entra-workload-migrator-agent:latest `
  --mode inventory --output /output/inventory.json
```

The agent produces an `inventory.json` file containing discovered services, scheduled tasks, service accounts, and installed software.

---

## Step 3: Generate Terraform Plans

Pass the inventory output to the plan generator:

```bash
python agent/inventory.py \
  --input output/inventory.json \
  --output output/migration_plan \
  --module landing_zone,entra_identity
```

This creates ready-to-apply `.tf` files under `output/migration_plan/`.

---

## Step 4: Apply the Terraform Configuration

```bash
cd output/migration_plan
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

The modules will:
- Scaffold an Azure landing zone (VNet, subnets, NSGs, resource groups)
- Create Entra ID service principals for each migrated workload
- Assign RBAC roles appropriate to the workload type
- Assign Microsoft 365 licenses to service accounts that require them

---

## Step 5: Monitor Drift

After migration, enable the drift detection module:

```bash
terraform apply -target=module.drift_detection
```

The drift dashboard is accessible at the Azure Monitor Workbook URL output by Terraform:

```bash
terraform output drift_dashboard_url
```

Drift checks run on the configured interval and will:
- Compare live Azure resource state against declared Terraform state
- Flag Entra ID role assignment mismatches
- Alert via Azure Monitor action groups when identity drift is detected

---

## Module Reference

| Module | Path | Purpose |
|---|---|---|
| `landing_zone` | `modules/landing_zone` | Provisions Azure networking, resource groups, and policies |
| `entra_identity` | `modules/entra_identity` | Creates service principals, assigns roles and M365 licenses |
| `drift_detection` | `modules/drift_detection` | Deploys drift monitoring logic app and dashboard workbook |

---

## Troubleshooting

### Agent fails to connect to Azure

Ensure the host running the agent has network access to `management.azure.com` and `graph.microsoft.com`. If behind a proxy, set:

```bash
export HTTPS_PROXY=http://proxy.corp.example.com:8080
```

### Terraform state lock errors

If a previous apply was interrupted, release the state lock:

```bash
terraform force-unlock <lock-id>
```

### Entra ID role assignment quota exceeded

Azure limits role assignments per subscription. Review and clean up stale assignments before re-running:

```bash
az role assignment list --subscription <id> --query "[?principalType=='ServicePrincipal']" -o table
```

---

## Security Considerations

- All service principal credentials are stored in Azure Key Vault, never in Terraform state.
- The migration agent runs as a non-root user inside the container.
- Entra ID service principals are created with least-privilege roles by default.
- Drift detection alerts are sent to the security team action group configured in `variables.tf`.
