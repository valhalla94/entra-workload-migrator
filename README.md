# entra-workload-migrator

[![CI Quality Checks](https://github.com/valhalla94/entra-workload-migrator/actions/workflows/ci.yml/badge.svg)](https://github.com/valhalla94/entra-workload-migrator/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Python](https://img.shields.io/badge/Python-3.11+-3776AB.svg?logo=python)](https://www.python.org/)
[![Terraform](https://img.shields.io/badge/Terraform->=1.7-623CE4.svg?logo=terraform)](https://www.terraform.io/)
[![Azure Entra ID](https://img.shields.io/badge/Entra_ID-0078D4.svg?logo=microsoft)](https://entra.microsoft.com/)



A Terraform-driven tool to migrate on-premises Windows and Linux workloads to Azure
while automatically provisioning Entra ID identities and Microsoft 365 integrations.
Eliminates manual coordination of identity, licensing, and infrastructure during cloud
migrations by combining Terraform automation with Entra ID provisioning and Docker-based
migration agents.

## Features

- **Terraform Landing Zone Modules** – Scaffold Azure landing zones and auto-assign Entra
  ID roles and Microsoft 365 licenses to migrated workload service accounts.
- **Docker Migration Agent** – Runs on Windows and Linux hosts to inventory on-premises
  resources and emit ready-to-apply Terraform plans.
- **Drift Detection Dashboard** – Compares live Azure resource state against declared
  Terraform configs and flags identity mismatches in Entra ID.

## Requirements

- Python 3.11+
- Terraform 1.7+
- Docker 24+
- Azure CLI (`az`) authenticated to your target tenant

## Installation

```bash
git clone https://github.com/your-org/entra-workload-migrator.git
cd entra-workload-migrator
python -m venv .venv && source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r requirements.txt
cp .env.example .env   # fill in tenant ID, client ID/secret, subscription ID
```

## Usage

### Run the migration agent (inventory mode)

```bash
# On a Linux host
python -m migrator.agent inventory --output ./plans/host1.tfplan.json

# Via Docker
docker run --rm -v $(pwd)/plans:/plans \
  ghcr.io/your-org/entra-workload-migrator:latest \
  inventory --output /plans/host1.tfplan.json
```

### Apply a generated Terraform plan

```bash
python -m migrator.cli apply --plan ./plans/host1.tfplan.json --auto-approve
```

### Launch the drift detection dashboard

```bash
python -m migrator.dashboard --port 8080
# Open http://localhost:8080 in your browser
```

### Provision Entra ID identities for a workload

```bash
python -m migrator.cli entra provision \
  --workload-name myapp \
  --role "Contributor" \
  --m365-license "ENTERPRISEPREMIUM"
```

## Project Layout

```
entra-workload-migrator/
├── migrator/          # Core Python package
│   ├── agent/         # Docker-based inventory agent
│   ├── cli/           # CLI entry points
│   ├── dashboard/     # Drift detection dashboard
│   └── terraform/     # Terraform plan generator & runner
├── modules/           # Reusable HCL Terraform modules
│   ├── landing_zone/
│   └── entra_identity/
├── docker/            # Dockerfiles for agent images
├── tests/
├── requirements.txt
└── pyproject.toml
```

## License

MIT