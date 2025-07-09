terraform {
  required_providers {
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.47"
    }
  }
}

# ------------------------------------------------------------------
# Data sources
# ------------------------------------------------------------------

data "azuread_client_config" "current" {}

data "azuread_application_published_app_ids" "well_known" {}

data "azuread_service_principal" "msgraph" {
  client_id = data.azuread_application_published_app_ids.well_known.result["MicrosoftGraph"]
}

# ------------------------------------------------------------------
# Service account application + service principal
# ------------------------------------------------------------------

resource "azuread_application" "workload" {
  for_each     = var.service_accounts
  display_name = each.value.display_name
  description  = "Managed by entra-workload-migrator for workload: ${each.key}"

  owners = [data.azuread_client_config.current.object_id]

  dynamic "required_resource_access" {
    for_each = length(each.value.msgraph_roles) > 0 ? [1] : []
    content {
      resource_app_id = data.azuread_application_published_app_ids.well_known.result["MicrosoftGraph"]

      dynamic "resource_access" {
        for_each = each.value.msgraph_roles
        content {
          id   = data.azuread_service_principal.msgraph.app_role_ids[resource_access.value]
          type = "Role"
        }
      }
    }
  }

  tags = concat(
    ["migrated-workload", "terraform-managed"],
    each.value.extra_tags
  )
}

resource "azuread_service_principal" "workload" {
  for_each  = var.service_accounts
  client_id = azuread_application.workload[each.key].client_id

  app_role_assignment_required = false

  owners = [data.azuread_client_config.current.object_id]
}

resource "azuread_service_principal_password" "workload" {
  for_each             = { for k, v in var.service_accounts : k => v if v.generate_secret }
  service_principal_id = azuread_service_principal.workload[each.key].object_id
  rotate_when_changed = {
    rotation = var.secret_rotation_trigger
  }
}

# ------------------------------------------------------------------
# Entra ID directory role assignments
# ------------------------------------------------------------------

locals {
  # Flatten service_account -> role pairs into a deduplicated map
  role_assignments = merge([
    for sa_key, sa_val in var.service_accounts : {
      for role in sa_val.directory_roles :
      "${sa_key}__${role}" => {
        service_account_key = sa_key
        role_name           = role
      }
    }
  ]...)
}

data "azuread_directory_role" "assigned" {
  for_each     = toset(flatten([for v in var.service_accounts : v.directory_roles]))
  display_name = each.value
}

resource "azuread_directory_role_assignment" "workload" {
  for_each            = local.role_assignments
  role_id             = data.azuread_directory_role.assigned[each.value.role_name].template_id
  principal_object_id = azuread_service_principal.workload[each.value.service_account_key].object_id
}

# ------------------------------------------------------------------
# Microsoft 365 license assignment via group membership
# ------------------------------------------------------------------

resource "azuread_group" "license" {
  for_each         = var.license_groups
  display_name     = each.value.display_name
  security_enabled = true
  mail_enabled     = false
  description      = "License group for SKU ${each.key} – managed by entra-workload-migrator"

  assignable_to_role = false
  owners             = [data.azuread_client_config.current.object_id]
}

resource "azuread_group_member" "license" {
  for_each = merge([
    for group_key, group_val in var.license_groups : {
      for sa_key in group_val.service_account_keys :
      "${group_key}__${sa_key}" => {
        group_key           = group_key
        service_account_key = sa_key
      }
    }
  ]...)

  group_object_id  = azuread_group.license[each.value.group_key].object_id
  member_object_id = azuread_service_principal.workload[each.value.service_account_key].object_id
}

# ------------------------------------------------------------------
# App role assignments (MS Graph)
# ------------------------------------------------------------------

resource "azuread_app_role_assignment" "msgraph" {
  for_each = merge([
    for sa_key, sa_val in var.service_accounts : {
      for role in sa_val.msgraph_roles :
      "${sa_key}__${role}" => {
        service_account_key = sa_key
        role_name           = role
      }
    }
  ]...)

  app_role_id         = data.azuread_service_principal.msgraph.app_role_ids[each.value.role_name]
  principal_object_id = azuread_service_principal.workload[each.value.service_account_key].object_id
  resource_object_id  = data.azuread_service_principal.msgraph.object_id
}
