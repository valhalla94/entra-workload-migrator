variable "resource_group_name" {
  description = "Name of the Azure resource group for the landing zone"
  type        = string
}

variable "location" {
  description = "Azure region where resources will be deployed"
  type        = string
  default     = "eastus"
}

variable "environment" {
  description = "Deployment environment (e.g. dev, staging, prod)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

variable "workload_name" {
  description = "Name of the workload being migrated"
  type        = string
}

variable "tags" {
  description = "Map of tags to apply to all resources in the landing zone"
  type        = map(string)
  default     = {}
}

variable "vnet_address_space" {
  description = "List of address spaces for the virtual network"
  type        = list(string)
  default     = ["10.0.0.0/16"]

  validation {
    condition     = length(var.vnet_address_space) > 0
    error_message = "At least one address space must be provided for the virtual network."
  }
}

variable "subnet_prefixes" {
  description = "Map of subnet names to their CIDR prefixes"
  type        = map(string)
  default = {
    workload  = "10.0.1.0/24"
    mgmt      = "10.0.2.0/24"
    endpoints = "10.0.3.0/24"
  }
}

variable "enable_ddos_protection" {
  description = "Whether to enable DDoS protection on the virtual network"
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Number of days to retain diagnostic logs"
  type        = number
  default     = 30

  validation {
    condition     = var.log_retention_days >= 7 && var.log_retention_days <= 365
    error_message = "Log retention must be between 7 and 365 days."
  }
}

variable "allowed_source_ip_ranges" {
  description = "List of source IP ranges permitted inbound to the workload subnet"
  type        = list(string)
  default     = []
}
