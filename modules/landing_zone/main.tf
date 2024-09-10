terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.80"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.45"
    }
  }
  required_version = ">= 1.6.0"
}

# -----------------------------------------------------------------
# Resource Group for the migrated workload landing zone
# -----------------------------------------------------------------
resource "azurerm_resource_group" "landing_zone" {
  name     = var.resource_group_name
  location = var.location

  tags = merge(var.common_tags, {
    module      = "landing_zone"
    environment = var.environment
    migrated_at = timestamp()
  })
}

# -----------------------------------------------------------------
# Virtual Network & Subnets
# -----------------------------------------------------------------
resource "azurerm_virtual_network" "workload_vnet" {
  name                = "${var.workload_name}-vnet"
  location            = azurerm_resource_group.landing_zone.location
  resource_group_name = azurerm_resource_group.landing_zone.name
  address_space       = var.vnet_address_space

  tags = var.common_tags
}

resource "azurerm_subnet" "workload_subnet" {
  for_each = var.subnets

  name                 = each.key
  resource_group_name  = azurerm_resource_group.landing_zone.name
  virtual_network_name = azurerm_virtual_network.workload_vnet.name
  address_prefixes     = each.value.address_prefixes

  dynamic "delegation" {
    for_each = lookup(each.value, "delegation", null) != null ? [each.value.delegation] : []
    content {
      name = delegation.value.name
      service_delegation {
        name    = delegation.value.service_name
        actions = delegation.value.actions
      }
    }
  }
}

# -----------------------------------------------------------------
# Network Security Group
# -----------------------------------------------------------------
resource "azurerm_network_security_group" "workload_nsg" {
  name                = "${var.workload_name}-nsg"
  location            = azurerm_resource_group.landing_zone.location
  resource_group_name = azurerm_resource_group.landing_zone.name

  dynamic "security_rule" {
    for_each = var.nsg_rules
    content {
      name                       = security_rule.value.name
      priority                   = security_rule.value.priority
      direction                  = security_rule.value.direction
      access                     = security_rule.value.access
      protocol                   = security_rule.value.protocol
      source_port_range          = security_rule.value.source_port_range
      destination_port_range     = security_rule.value.destination_port_range
      source_address_prefix      = security_rule.value.source_address_prefix
      destination_address_prefix = security_rule.value.destination_address_prefix
    }
  }

  tags = var.common_tags
}

resource "azurerm_subnet_network_security_group_association" "workload" {
  for_each = azurerm_subnet.workload_subnet

  subnet_id                 = each.value.id
  network_security_group_id = azurerm_network_security_group.workload_nsg.id
}

# -----------------------------------------------------------------
# Entra ID (Azure AD) Service Principal for the migrated workload
# -----------------------------------------------------------------
data "azuread_application_published_app_ids" "well_known" {}

resource "azuread_application" "workload_app" {
  display_name = "svc-${var.workload_name}-${var.environment}"
  owners       = var.app_owners

  web {
    implicit_grant {
      access_token_issuance_enabled = false
    }
  }

  tags = ["workload-migration", var.environment, var.workload_name]
}

resource "azuread_service_principal" "workload_sp" {
  client_id = azuread_application.workload_app.client_id
  owners    = var.app_owners

  feature_tags {
    enterprise = true
    hide       = false
  }
}

resource "azuread_service_principal_password" "workload_sp_secret" {
  service_principal_id = azuread_service_principal.workload_sp.id
  end_date_relative    = "8760h" # 1 year

  rotate_when_changed = {
    rotation = var.secret_rotation_trigger
  }
}

# Store secret in Key Vault
resource "azurerm_key_vault_secret" "sp_client_secret" {
  name         = "${var.workload_name}-sp-secret"
  value        = azuread_service_principal_password.workload_sp_secret.value
  key_vault_id = var.key_vault_id

  content_type    = "application/json"
  expiration_date = timeadd(timestamp(), "8760h")

  tags = var.common_tags

  lifecycle {
    ignore_changes = [expiration_date]
  }
}

# -----------------------------------------------------------------
# Entra ID Role Assignments
# -----------------------------------------------------------------
data "azurerm_subscription" "current" {}

resource "azurerm_role_assignment" "workload_roles" {
  for_each = { for role in var.azure_role_assignments : role.role_definition_name => role }

  scope                = coalesce(
    lookup(each.value, "scope", null),
    azurerm_resource_group.landing_zone.id
  )
  role_definition_name = each.value.role_definition_name
  principal_id         = azuread_service_principal.workload_sp.object_id

  condition         = lookup(each.value, "condition", null)
  condition_version = lookup(each.value, "condition", null) != null ? "2.0" : null
}

# -----------------------------------------------------------------
# Microsoft 365 License Assignment via Entra ID Group
# -----------------------------------------------------------------
resource "azuread_group" "workload_license_group" {
  count = var.assign_m365_licenses ? 1 : 0

  display_name     = "grp-${var.workload_name}-m365-${var.environment}"
  mail_enabled     = false
  security_enabled = true
  description      = "License assignment group for migrated workload: ${var.workload_name}"

  owners = var.app_owners
  members = concat(
    [azuread_service_principal.workload_sp.object_id],
    var.additional_group_members
  )
}

resource "azuread_group_member" "sp_to_license_group" {
  count = var.assign_m365_licenses ? 1 : 0

  group_object_id  = azuread_group.workload_license_group[0].object_id
  member_object_id = azuread_service_principal.workload_sp.object_id
}
