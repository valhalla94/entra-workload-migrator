terraform {
  required_providers {
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.47"
    }
  }
}

# --- Service Principal for migrated workload ---
resource "azuread_application" "workload_app" {
  for_each     = var.workload_service_accounts
  display_name = "${var.environment}-${each.key}-sp"

  tags = [
    "environment:${var.environment}",
    "managed-by:terraform",
    "migrated-workload:${each.key}",
  ]
}

resource "azuread_service_principal" "workload_sp" {
  for_each       = azuread_application.workload_app
  client_id      = each.value.client_id
  use_existing   = false

  tags = [
    "environment:${var.environment}",
    "managed-by:terraform",
  ]
}

# --- Entra ID Directory Role Assignments ---
data "azuread_directory_role" "assigned_roles" {
  for_each     = toset(flatten([for sa in var.workload_service_accounts : sa.directory_roles]))
  display_name = each.key
}

resource "azuread_directory_role_assignment" "workload_role" {
  for_each = {
    for pair in flatten([
      for sa_key, sa in var.workload_service_accounts : [
        for role in sa.directory_roles : {
          key      = "${sa_key}-${role}"
          sa_key   = sa_key
          role     = role
        }
      ]
    ]) : pair.key => pair
  }

  role_definition_id = data.azuread_directory_role.assigned_roles[each.value.role].template_id
  principal_object_id = azuread_service_principal.workload_sp[each.value.sa_key].object_id
}

# --- Microsoft 365 License Assignment ---
data "azuread_user" "license_users" {
  for_each            = var.m365_license_assignments
  user_principal_name = each.value.upn
}

resource "azuread_user" "migrated_user" {
  for_each            = { for k, v in var.workload_service_accounts : k => v if v.create_user }
  user_principal_name = "${each.key}-svc@${var.tenant_domain}"
  display_name        = "${each.key} Service Account"
  mail_nickname       = "${each.key}-svc"
  password            = each.value.initial_password
  force_password_change = true

  job_title   = "Migrated Workload Service Account"
  department  = each.value.department

  lifecycle {
    ignore_changes = [password]
  }
}

resource "azuread_group" "workload_license_group" {
  count            = var.create_license_group ? 1 : 0
  display_name     = "${var.environment}-migrated-workloads-m365"
  security_enabled = true
  mail_enabled     = false
  description      = "Group for assigning M365 licenses to migrated workload service accounts in ${var.environment}"

  members = concat(
    [for sp in azuread_service_principal.workload_sp : sp.object_id],
    [for u in azuread_user.migrated_user : u.object_id]
  )
}
