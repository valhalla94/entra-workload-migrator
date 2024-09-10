variable "workload_name" {
  description = "Short name for the migrated workload (used in resource naming)"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{3,24}$", var.workload_name))
    error_message = "workload_name must be 3-24 characters, lowercase alphanumeric and hyphens only."
  }
}

variable "environment" {
  description = "Deployment environment (dev, staging, prod)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "location" {
  description = "Azure region for the landing zone resources"
  type        = string
  default     = "eastus"
}

variable "resource_group_name" {
  description = "Name of the resource group to create for the landing zone"
  type        = string
}

variable "vnet_address_space" {
  description = "CIDR address space for the workload virtual network"
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "subnets" {
  description = "Map of subnet configurations keyed by subnet name"
  type = map(object({
    address_prefixes = list(string)
    delegation = optional(object({
      name         = string
      service_name = string
      actions      = list(string)
    }))
  }))
  default = {
    workload = {
      address_prefixes = ["10.0.1.0/24"]
    }
    management = {
      address_prefixes = ["10.0.2.0/24"]
    }
  }
}

variable "nsg_rules" {
  description = "List of NSG security rules to apply to the workload subnet"
  type = list(object({
    name                       = string
    priority                   = number
    direction                  = string
    access                     = string
    protocol                   = string
    source_port_range          = string
    destination_port_range     = string
    source_address_prefix      = string
    destination_address_prefix = string
  }))
  default = [
    {
      name                       = "AllowHTTPS"
      priority                   = 100
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = "443"
      source_address_prefix      = "VirtualNetwork"
      destination_address_prefix = "*"
    },
    {
      name                       = "DenyAllInbound"
      priority                   = 4096
      direction                  = "Inbound"
      access                     = "Deny"
      protocol                   = "*"
      source_port_range          = "*"
      destination_port_range     = "*"
      source_address_prefix      = "*"
      destination_address_prefix = "*"
    }
  ]
}

variable "app_owners" {
  description = "List of Entra ID object IDs that own the workload application and service principal"
  type        = list(string)
  default     = []
}

variable "azure_role_assignments" {
  description = "List of Azure RBAC role assignments to grant the workload service principal"
  type = list(object({
    role_definition_name = string
    scope                = optional(string)
    condition            = optional(string)
  }))
  default = [
    {
      role_definition_name = "Contributor"
    }
  ]
}

variable "key_vault_id" {
  description = "Resource ID of the Azure Key Vault where the SP client secret will be stored"
  type        = string
}

variable "assign_m365_licenses" {
  description = "Whether to create an Entra ID group for Microsoft 365 license assignment"
  type        = bool
  default     = false
}

variable "additional_group_members" {
  description = "Additional Entra ID object IDs to add to the M365 license group"
  type        = list(string)
  default     = []
}

variable "secret_rotation_trigger" {
  description = "Arbitrary string; change this value to force SP secret rotation on next apply"
  type        = string
  default     = "v1"
}

variable "common_tags" {
  description = "Common tags applied to all resources in the landing zone"
  type        = map(string)
  default = {
    managed_by = "terraform"
    project    = "entra-workload-migrator"
  }
}
