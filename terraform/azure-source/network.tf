# The source network: web and app servers, a subnet for PostgreSQL and one for the VPN gateway.

data "azurerm_resource_group" "this" {
  name = var.resource_group
}

locals {
  rg       = data.azurerm_resource_group.this.name
  location = data.azurerm_resource_group.this.location
  tags     = { project = "azure-to-gcp-migration", managed_by = "terraform" }
  subnets  = { web = "10.30.0.0/24", app = "10.30.1.0/24" }
}

resource "azurerm_virtual_network" "this" {
  name                = "vnet-shop"
  resource_group_name = local.rg
  location            = local.location
  address_space       = ["10.30.0.0/16"]
  tags                = local.tags
}

resource "azurerm_subnet" "vm" {
  for_each = local.subnets

  name                 = "snet-${each.key}"
  resource_group_name  = local.rg
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [each.value]
}

resource "azurerm_subnet" "db" {
  name                 = "snet-db"
  resource_group_name  = local.rg
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = ["10.30.2.0/24"]
  # PostgreSQL uses this for its log archive. Declared so that Terraform does not remove it.
  service_endpoints = ["Microsoft.Storage"]

  delegation {
    name = "postgresql"

    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

# Azure requires this exact name for the VPN gateway subnet.
resource "azurerm_subnet" "gateway" {
  name                 = "GatewaySubnet"
  resource_group_name  = local.rg
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = ["10.30.255.0/27"]
}

# Inbound from the internet only from one address. Azure blocks the rest of the internet by default,
# and the last rule also closes the open traffic it would allow inside the network.
locals {
  nsg_rules = {
    web = [
      { name = "http-from-my-ip", priority = 100, access = "Allow", port = "80", source = var.my_ip },
      { name = "ssh-from-my-ip", priority = 110, access = "Allow", port = "22", source = var.my_ip },
      # Google's load balancer and its health checks arrive over the VPN from these two ranges.
      { name = "http-from-google-lb-1", priority = 120, access = "Allow", port = "80", source = "130.211.0.0/22" },
      { name = "http-from-google-lb-2", priority = 130, access = "Allow", port = "80", source = "35.191.0.0/16" },
      { name = "deny-network", priority = 4000, access = "Deny", port = "*", source = "VirtualNetwork" },
    ]
    app = [
      { name = "http-from-web", priority = 100, access = "Allow", port = "80", source = local.subnets.web },
      { name = "rdp-from-my-ip", priority = 110, access = "Allow", port = "3389", source = var.my_ip },
      { name = "deny-network", priority = 4000, access = "Deny", port = "*", source = "VirtualNetwork" },
    ]
  }
}

resource "azurerm_network_security_group" "vm" {
  for_each = local.nsg_rules

  name                = "nsg-${each.key}"
  resource_group_name = local.rg
  location            = local.location
  tags                = local.tags

  dynamic "security_rule" {
    for_each = each.value

    content {
      name                       = security_rule.value.name
      priority                   = security_rule.value.priority
      direction                  = "Inbound"
      access                     = security_rule.value.access
      protocol                   = security_rule.value.port == "*" ? "*" : "Tcp"
      source_port_range          = "*"
      destination_port_range     = security_rule.value.port
      source_address_prefix      = security_rule.value.source
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "vm" {
  for_each = azurerm_subnet.vm

  subnet_id                 = each.value.id
  network_security_group_id = azurerm_network_security_group.vm[each.key].id
}

resource "azurerm_private_dns_zone" "internal" {
  name                = var.internal_zone
  resource_group_name = local.rg
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "internal" {
  name                  = "link-vnet-shop"
  resource_group_name   = local.rg
  private_dns_zone_name = azurerm_private_dns_zone.internal.name
  virtual_network_id    = azurerm_virtual_network.this.id
  tags                  = local.tags
}
