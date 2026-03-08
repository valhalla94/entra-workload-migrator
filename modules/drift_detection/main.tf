terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 3.0.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = ">= 2.0.0"
    }
  }
}

# Fetch current state of all service principals in Entra ID
data "azuread_service_principals" "migrated" {
  display_names = var.service_principal_names
}

# Fetch current role assignments for each service principal
data "azurerm_role_assignment" "current" {
  for_each = toset(var.service_principal_names)

  # Resolved object IDs from fetched service principals
  principal_id = lookup(
    { for sp in data.azuread_service_principals.migrated.service_principals : sp.display_name => sp.object_id },
    each.key,
    null
  )

  scope = var.drift_scope
}

# Null resource used to trigger drift check script via local-exec
resource "null_resource" "drift_check" {
  triggers = {
    # Re-run whenever declared principal list or scope changes
    principal_hash = sha256(join(",", sort(var.service_principal_names)))
    scope          = var.drift_scope
    timestamp      = var.force_recheck ? timestamp() : "static"
  }

  provisioner "local-exec" {
    interpreter = var.use_powershell ? ["pwsh", "-Command"] : ["/bin/bash", "-c"]
    command     = <<-EOT
      python3 ${path.module}/../../agent/drift_report.py \
        --scope "${var.drift_scope}" \
        --principals "${join(",", var.service_principal_names)}" \
        --expected-roles "${join(",", var.expected_roles)}" \
        --output-dir "${var.report_output_dir}" \
        --severity-threshold "${var.alert_severity_threshold}"
    EOT
  }
}

# Storage account for persisting drift reports
resource "azurerm_storage_account" "drift_reports" {
  count = var.enable_report_storage ? 1 : 0

  name                     = var.report_storage_account_name
  resource_group_name      = var.resource_group_name
  location                 = var.location
  account_tier             = "Standard"
  account_replication_type = "LRS"

  # Fix: enforce minimum TLS and disable public blob access
  min_tls_version          = "TLS1_2"
  allow_nested_items_to_be_public = false

  tags = merge(var.tags, {
    purpose = "drift-detection-reports"
    managed_by = "entra-workload-migrator"
  })
}

resource "azurerm_storage_container" "reports" {
  count = var.enable_report_storage ? 1 : 0

  name                  = "drift-reports"
  storage_account_name  = azurerm_storage_account.drift_reports[0].name
  container_access_type = "private"
}

# Logic App or alert rule to notify on identity mismatches
resource "azurerm_monitor_action_group" "drift_alerts" {
  count = var.enable_alerts ? 1 : 0

  name                = "drift-identity-alerts"
  resource_group_name = var.resource_group_name
  short_name          = "driftAlert"

  email_receiver {
    name          = "drift-admin"
    email_address = var.alert_email
    # Fix: set use_common_alert_schema to true for consistent payload format
    use_common_alert_schema = true
  }

  tags = var.tags
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "identity_mismatch" {
  count = var.enable_alerts ? 1 : 0

  name                = "entra-identity-mismatch-alert"
  resource_group_name = var.resource_group_name
  location            = var.location

  evaluation_frequency = "PT${var.drift_check_interval_minutes}M"
  window_duration      = "PT${var.drift_check_interval_minutes * 2}M"
  scopes               = [var.log_analytics_workspace_id]
  severity             = var.alert_severity_level

  criteria {
    query                   = <<-QUERY
      DriftDetectionLogs_CL
      | where TimeGenerated >= ago(${var.drift_check_interval_minutes}m)
      | where MismatchType_s in ("role_missing", "role_excess", "principal_not_found")
      | where Severity_s == "${var.alert_severity_threshold}"
      | summarize MismatchCount = count() by MismatchType_s, PrincipalName_s
      | where MismatchCount > 0
    QUERY
    time_aggregation_method = "Count"
    threshold               = 0
    operator                = "GreaterThan"

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.drift_alerts[0].id]
  }

  tags = var.tags
}

output "drift_report_container_url" {
  description = "URL of the blob container storing drift reports"
  value = var.enable_report_storage ? "https://${azurerm_storage_account.drift_reports[0].name}.blob.core.windows.net/drift-reports" : null
}

output "action_group_id" {
  description = "Resource ID of the drift alert action group"
  value       = var.enable_alerts ? azurerm_monitor_action_group.drift_alerts[0].id : null
}
