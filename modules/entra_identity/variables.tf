variable "service_accounts" {
  description = "Map of workload service accounts to provision in Entra ID."
  type = map(object({
    display_name     = string
    generate_secret  = optional(bool, false)
    directory_roles  = optional(list(string), [])
    msgraph_roles    = optional(list(string), [])
    extra_tags       = optional(list(string), [])
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.service_accounts :
      can(regex("^[a-z0-9_-]+$", k))
    ])
    error_message = "Service account keys must contain only lowercase letters, digits, hyphens, and underscores."
  }
}

variable "license_groups" {
  description = "Map of Microsoft 365 license SKU keys to Entra ID group definitions and the service accounts that should be members."
  type = map(object({
    display_name         = string
    service_account_keys = list(string)
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.license_groups :
      length(v.service_account_keys) > 0
    ])
    error_message = "Each license group must reference at least one service account key."
  }
}

variable "secret_rotation_trigger" {
  description = "An arbitrary string that, when changed, forces rotation of all generated service principal secrets."
  type        = string
  default     = "initial"

  validation {
    condition     = length(var.secret_rotation_trigger) >= 1
    error_message = "secret_rotation_trigger must be a non-empty string."
  }
}
