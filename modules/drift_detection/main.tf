terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.0"
    }
  }
}

locals {
  drift_check_interval_seconds = var.check_interval_minutes * 60

  entra_identity_keys = toset([
    for sp in var.expected_service_principals : sp.display_name
  ])

  resource_group_keys = toset([
    for rg in var.expected_resource_groups : rg.name
  ])
}

# Data sources to fetch live Azure state
data "azurerm_resource_group" "live" {
  for_each = local.resource_group_keys
  name     = each.key
}

data "azuread_service_principal" "live" {
  for_each     = local.entra_identity_keys
  display_name = each.key
}

# Log Analytics Workspace for drift detection telemetry
resource "azurerm_log_analytics_workspace" "drift" {
  name                = "${var.project_name}-drift-detection"
  location            = var.location
  resource_group_name = var.monitoring_resource_group
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days

  tags = merge(var.tags, {
    component = "drift-detection"
    managed_by = "terraform"
  })
}

# Application Insights for drift dashboard
resource "azurerm_application_insights" "drift" {
  name                = "${var.project_name}-drift-insights"
  location            = var.location
  resource_group_name = var.monitoring_resource_group
  workspace_id        = azurerm_log_analytics_workspace.drift.id
  application_type    = "web"

  tags = merge(var.tags, {
    component = "drift-detection"
    managed_by = "terraform"
  })
}

# Storage account for drift snapshots
resource "azurerm_storage_account" "drift_snapshots" {
  name                     = replace(lower("${var.project_name}driftsnapshots"), "-", "")
  resource_group_name      = var.monitoring_resource_group
  location                 = var.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  min_tls_version          = "TLS1_2"

  blob_properties {
    versioning_enabled = true

    delete_retention_policy {
      days = 30
    }
  }

  tags = merge(var.tags, {
    component = "drift-detection"
    managed_by = "terraform"
  })
}

resource "azurerm_storage_container" "snapshots" {
  name                  = "drift-snapshots"
  storage_account_name  = azurerm_storage_account.drift_snapshots.name
  container_access_type = "private"
}

resource "azurerm_storage_container" "identity_reports" {
  name                  = "identity-mismatch-reports"
  storage_account_name  = azurerm_storage_account.drift_snapshots.name
  container_access_type = "private"
}

# Azure Monitor Action Group for drift alerts
resource "azurerm_monitor_action_group" "drift_alerts" {
  name                = "${var.project_name}-drift-alerts"
  resource_group_name = var.monitoring_resource_group
  short_name          = "driftalert"

  dynamic "email_receiver" {
    for_each = var.alert_email_addresses
    content {
      name          = "email-${email_receiver.key}"
      email_address = email_receiver.value
    }
  }

  dynamic "webhook_receiver" {
    for_each = var.webhook_urls
    content {
      name        = "webhook-${webhook_receiver.key}"
      service_uri = webhook_receiver.value
    }
  }

  tags = var.tags
}

# Scheduled query rule to detect resource group drift
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "resource_group_drift" {
  name                = "${var.project_name}-rg-drift-alert"
  location            = var.location
  resource_group_name = var.monitoring_resource_group

  evaluation_frequency = "PT${var.check_interval_minutes}M"
  window_duration      = "PT${var.check_interval_minutes * 2}M"
  scopes               = [azurerm_log_analytics_workspace.drift.id]
  severity             = 2
  enabled              = true

  criteria {
    query                   = <<-QUERY
      DriftDetectionLogs_CL
      | where TimeGenerated > ago(${var.check_interval_minutes}m)
      | where DriftType_s == "ResourceGroup"
      | where Severity_s == "High"
      | summarize Count = count() by DriftType_s, ResourceName_s
      | where Count > 0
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
    action_groups = [azurerm_monitor_action_group.drift_alerts.id]
  }

  tags = var.tags
}

# Scheduled query rule to detect Entra ID identity mismatches
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "entra_identity_mismatch" {
  name                = "${var.project_name}-entra-identity-mismatch-alert"
  location            = var.location
  resource_group_name = var.monitoring_resource_group

  evaluation_frequency = "PT${var.check_interval_minutes}M"
  window_duration      = "PT${var.check_interval_minutes * 2}M"
  scopes               = [azurerm_log_analytics_workspace.drift.id]
  severity             = 1
  enabled              = true

  criteria {
    query                   = <<-QUERY
      DriftDetectionLogs_CL
      | where TimeGenerated > ago(${var.check_interval_minutes}m)
      | where DriftType_s == "EntraIdentity"
      | where MismatchType_s in ("RoleMismatch", "LicenseMismatch", "MissingServicePrincipal")
      | summarize Count = count() by MismatchType_s, IdentityName_s
      | where Count > 0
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
    action_groups = [azurerm_monitor_action_group.drift_alerts.id]
  }

  tags = var.tags
}

# Azure Function App to run drift comparison logic
resource "azurerm_service_plan" "drift" {
  name                = "${var.project_name}-drift-plan"
  resource_group_name = var.monitoring_resource_group
  location            = var.location
  os_type             = "Linux"
  sku_name            = "Y1"

  tags = var.tags
}

resource "azurerm_linux_function_app" "drift_detector" {
  name                       = "${var.project_name}-drift-detector"
  resource_group_name        = var.monitoring_resource_group
  location                   = var.location
  storage_account_name       = azurerm_storage_account.drift_snapshots.name
  storage_account_access_key = azurerm_storage_account.drift_snapshots.primary_access_key
  service_plan_id            = azurerm_service_plan.drift.id

  site_config {
    application_stack {
      python_version = "3.11"
    }
  }

  app_settings = {
    APPINSIGHTS_INSTRUMENTATIONKEY        = azurerm_application_insights.drift.instrumentation_key
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.drift.connection_string
    LOG_ANALYTICS_WORKSPACE_ID            = azurerm_log_analytics_workspace.drift.workspace_id
    SNAPSHOT_CONTAINER_NAME               = azurerm_storage_container.snapshots.name
    IDENTITY_REPORT_CONTAINER_NAME        = azurerm_storage_container.identity_reports.name
    CHECK_INTERVAL_MINUTES                = tostring(var.check_interval_minutes)
    FUNCTIONS_WORKER_RUNTIME              = "python"
    SCM_DO_BUILD_DURING_DEPLOYMENT        = "true"
  }

  identity {
    type = "SystemAssigned"
  }

  tags = merge(var.tags, {
    component = "drift-detector"
  })
}

# Role assignments for the drift detector function
resource "azurerm_role_assignment" "drift_reader" {
  scope                = var.subscription_scope
  role_definition_name = "Reader"
  principal_id         = azurerm_linux_function_app.drift_detector.identity[0].principal_id
}

resource "azurerm_role_assignment" "drift_log_contributor" {
  scope                = azurerm_log_analytics_workspace.drift.id
  role_definition_name = "Log Analytics Contributor"
  principal_id         = azurerm_linux_function_app.drift_detector.identity[0].principal_id
}
