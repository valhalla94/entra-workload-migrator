variable "service_principal_names" {
  description = "List of Entra ID service principal display names to monitor for drift"
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.service_principal_names) > 0
    error_message = "At least one service principal name must be provided for drift detection."
  }
}

variable "drift_scope" {
  description = "Azure resource scope at which to evaluate role assignment drift (e.g. subscription or resource group ID)"
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[a-f0-9-]+", var.drift_scope))
    error_message = "drift_scope must be a valid Azure subscription or resource group resource ID."
  }
}

variable "expected_roles" {
  description = "List of Azure role definition names that migrated service principals are expected to hold"
  type        = list(string)
  # Fix: was previously defaulting to empty list, causing false-positive mismatch alerts
  default     = ["Contributor"]
}

variable "resource_group_name" {
  description = "Resource group in which to provision drift detection infrastructure"
  type        = string
}

variable "location" {
  description = "Azure region for drift detection resources"
  type        = string
  default     = "eastus"
}

variable "enable_report_storage" {
  description = "Whether to provision a Storage Account for persisting drift reports"
  type        = bool
  default     = true
}

variable "report_storage_account_name" {
  description = "Name of the storage account used to store drift reports (must be globally unique, 3-24 lowercase alphanumeric)"
  type        = string
  default     = ""

  validation {
    condition     = var.report_storage_account_name == "" || can(regex("^[a-z0-9]{3,24}$", var.report_storage_account_name))
    error_message = "report_storage_account_name must be 3-24 lowercase alphanumeric characters."
  }
}

variable "report_output_dir" {
  description = "Local directory path where drift reports are written before optional upload"
  type        = string
  default     = "/tmp/drift-reports"
}

variable "enable_alerts" {
  description = "Whether to provision Azure Monitor alert rules for identity mismatch events"
  type        = bool
  default     = false
}

variable "alert_email" {
  description = "Email address to notify when identity drift is detected"
  type        = string
  default     = ""

  validation {
    condition     = var.alert_email == "" || can(regex("^[^@]+@[^@]+\\.[^@]+$", var.alert_email))
    error_message = "alert_email must be a valid email address or empty string."
  }
}

variable "alert_severity_threshold" {
  description = "Minimum mismatch severity level to include in drift reports and trigger alerts (low, medium, high, critical)"
  type        = string
  default     = "medium"

  validation {
    condition     = contains(["low", "medium", "high", "critical"], var.alert_severity_threshold)
    error_message = "alert_severity_threshold must be one of: low, medium, high, critical."
  }
}

variable "alert_severity_level" {
  description = "Azure Monitor alert severity level (0=Critical, 1=Error, 2=Warning, 3=Informational, 4=Verbose)"
  type        = number
  # Fix: corrected default from 0 (Critical) to 2 (Warning) to reduce alert fatigue for routine drift
  default     = 2

  validation {
    condition     = var.alert_severity_level >= 0 && var.alert_severity_level <= 4
    error_message = "alert_severity_level must be between 0 and 4."
  }
}

variable "drift_check_interval_minutes" {
  description = "How frequently (in minutes) the drift detection query runs"
  type        = number
  default     = 60

  validation {
    condition     = var.drift_check_interval_minutes >= 5 && var.drift_check_interval_minutes <= 1440
    error_message = "drift_check_interval_minutes must be between 5 and 1440."
  }
}

variable "log_analytics_workspace_id" {
  description = "Resource ID of the Log Analytics workspace where drift logs are ingested"
  type        = string
  default     = ""
}

variable "force_recheck" {
  description = "When true, forces the drift check null_resource to re-run on every apply by using a dynamic timestamp trigger"
  type        = bool
  default     = false
}

variable "use_powershell" {
  description = "Use PowerShell (pwsh) instead of bash to invoke the drift report script (required on Windows agents)"
  type        = bool
  default     = false
}

variable "tags" {
  description = "Map of tags to apply to all provisioned drift detection resources"
  type        = map(string)
  default     = {}
}
