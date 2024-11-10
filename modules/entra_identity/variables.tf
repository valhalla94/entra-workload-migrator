variable "environment" {
  type        = string
  description = "Deployment environment name (e.g. dev, staging, prod)."

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "tenant_domain" {
  type        = string
  description = "Primary Entra ID tenant domain (e.g. contoso.onmicrosoft.com)."
}

variable "workload_service_accounts" {
  type = map(object({
    directory_roles  = list(string)
    create_user      = bool
    initial_password = optional(string, null)
    department       = optional(string, "IT Operations")
  }))
  description = "Map of workload identifiers to their Entra ID configuration. Each entry defines directory roles to assign and whether a cloud user should be created."

  default = {}

  validation {
    condition = alltrue([
      for sa in var.workload_service_accounts :
      !sa.create_user || sa.initial_password != null
    ])
    error_message = "initial_password must be set for any service account where create_user is true."
  }
}

variable "m365_license_assignments" {
  type = map(object({
    upn      = string
    sku_ids  = list(string)
  }))
  description = "Map of label to existing Entra user UPN and the M365 SKU IDs to assign. Used for pre-existing accounts that need license updates post-migration."
  default     = {}
}

variable "create_license_group" {
  type        = bool
  description = "When true, creates a security group and adds all migrated service principals and users as members for group-based M365 licensing."
  default     = true
}
