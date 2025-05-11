variable "project_name" {
  description = "Unique name prefix for all drift detection resources"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{3,24}$", var.project_name))
    error_message = "project_name must be 3-24 characters, lowercase alphanumeric and hyphens only."
  }
}

variable "location" {
  description = "Azure region where drift detection resources will be deployed"
  type        = string
  default     = "eastus"
}

variable "monitoring_resource_group" {
  description = "Name of the resource group for drift detection and monitoring resources"
  type        = string
}

variable "subscription_scope" {
  description = "Subscription resource ID used for the Reader role assignment on the drift detector identity"
  type        = string
}

variable "check_interval_minutes" {
  description = "How frequently (in minutes) the drift detection function should run and alerts should evaluate"
  type        = number
  default     = 15

  validation {
    condition     = var.check_interval_minutes >= 5 && var.check_interval_minutes <= 1440
    error_message = "check_interval_minutes must be between 5 and 1440 (24 hours)."
  }
}

variable "log_retention_days" {
  description = "Number of days to retain logs in the Log Analytics workspace"
  type        = number
  default     = 90

  validation {
    condition     = contains([30, 60, 90, 120, 180, 270, 365, 550, 730], var.log_retention_days)
    error_message = "log_retention_days must be one of the supported Log Analytics retention values."
  }
}

variable "expected_service_principals" {
  description = "List of Entra ID service principals expected to exist; used to detect identity mismatches"
  type = list(object({
    display_name = string
    expected_roles = optional(list(string), [])
    expected_licenses = optional(list(string), [])
  }))
  default = []
}

variable "expected_resource_groups" {
  description = "List of Azure resource groups expected to exist based on declared Terraform configuration"
  type = list(object({
    name     = string
    location = string
    tags     = optional(map(string), {})
  }))
  default = []
}

variable "alert_email_addresses" {
  description = "List of email addresses to notify when drift or identity mismatches are detected"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for e in var.alert_email_addresses : can(regex("^[^@]+@[^@]+\\.[^@]+$", e))])
    error_message = "All entries in alert_email_addresses must be valid email addresses."
  }
}

variable "webhook_urls" {
  description = "List of webhook URLs for external alerting integrations (e.g. Teams, Slack, PagerDuty)"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for url in var.webhook_urls : can(regex("^https://", url))])
    error_message = "All webhook_urls must use HTTPS."
  }
}

variable "tags" {
  description = "Map of tags to apply to all drift detection resources"
  type        = map(string)
  default     = {}
}
