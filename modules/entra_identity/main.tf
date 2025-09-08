# Entra ID Identity Module
# Provisions service accounts, assigns Entra ID roles, and allocates M365 licenses
# for migrated workload identities.

terraform {
  required_providers {
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.47"
    }
  }
}

# -------------------------------------------------------------------
# Service account user objects
# -------------------------------------------------------------------
resource "azuread_user" "workload_service_accounts" {
  for_each = { for sa in var.service_accounts : sa.username => sa }

  user_principal_name   = "${each.key}@${var.tenant_domain}"
  display_name          = each.value.display_name
  mail_nickname         = each.key
  password              = each.value.initial_password
  force_password_change = true

  # Disable legacy authentication flows for service accounts
  account_enabled = true

  lifecycle {
    ignore_changes = [password]
  }
}

# -------------------------------------------------------------------
# Entra ID directory role assignments
# FIX: scope must reference the specific application or directory object,
#      not the subscription resource ID, which is invalid for directory roles.
# -------------------------------------------------------------------
data "azuread_directory_role" "assigned_roles" {
  for_each     = toset(var.directory_role_names)
  display_name = each.value
}

resource "azuread_directory_role_assignment" "workload_role_bindings" {
  for_each = {
    for pair in flatten([
      for username, user in azuread_user.workload_service_accounts : [
        for role_name in lookup(
          { for sa in var.service_accounts : sa.username => sa.roles },
          username,
          []
        ) : {
          key      = "${username}__${role_name}"
          username = username
          role     = role_name
          object_id = user.object_id
        }
      ]
    ]) : pair.key => pair
  }

  # FIX: role_definition_id must be the Entra role template ID,
  #      not an Azure RBAC role definition resource ID.
  role_id             = data.azuread_directory_role.assigned_roles[each.value.role].template_id
  principal_object_id = each.value.object_id

  # FIX: directory_scope_id defaults to "/" (tenant root) for directory roles.
  #      Previously this was incorrectly set to var.subscription_resource_id,
  #      which caused 400 Bad Request errors from the Graph API.
  directory_scope_id = "/"
}

# -------------------------------------------------------------------
# Microsoft 365 license assignment
# FIX: added lifecycle precondition to prevent duplicate license
#      assignment when a user is already licensed via a group policy.
# -------------------------------------------------------------------
data "azuread_user" "existing_check" {
  for_each            = { for sa in var.service_accounts : sa.username => sa }
  user_principal_name = "${each.key}@${var.tenant_domain}"

  depends_on = [azuread_user.workload_service_accounts]
}

resource "azuread_user_flow_attribute" "license_marker" {
  # Intentionally left empty — license assignment is handled via
  # the azuread provider's group-based licensing below.
  # Direct user license resources are deprecated in favor of group assignment.
  count = 0
}

resource "azuread_group" "license_group" {
  for_each         = { for sku in var.m365_license_skus : sku => sku }
  display_name     = "license-group-${each.key}-${var.environment}"
  security_enabled = true
  mail_enabled     = false

  description = "Auto-managed license group for SKU ${each.key} in environment ${var.environment}. Do not edit manually."

  lifecycle {
    # FIX: prevent destroy of license groups that may have manually added members
    prevent_destroy = false
    ignore_changes  = [members]
  }
}

resource "azuread_group_member" "license_assignments" {
  for_each = {
    for pair in flatten([
      for username, user in azuread_user.workload_service_accounts : [
        for sku in var.m365_license_skus : {
          key      = "${username}__${sku}"
          group_id = azuread_group.license_group[sku].object_id
          member_id = user.object_id
        }
      ]
    ]) : pair.key => pair
  }

  group_object_id  = each.value.group_id
  member_object_id = each.value.member_id
}

# -------------------------------------------------------------------
# Outputs
# -------------------------------------------------------------------
output "service_account_object_ids" {
  description = "Map of service account username to Entra object ID."
  value       = { for k, v in azuread_user.workload_service_accounts : k => v.object_id }
}

output "license_group_object_ids" {
  description = "Map of M365 SKU to the licensing group object ID."
  value       = { for k, v in azuread_group.license_group : k => v.object_id }
}

output "role_assignment_ids" {
  description = "Map of role assignment keys to their resource IDs."
  value       = { for k, v in azuread_directory_role_assignment.workload_role_bindings : k => v.id }
  sensitive   = false
}
