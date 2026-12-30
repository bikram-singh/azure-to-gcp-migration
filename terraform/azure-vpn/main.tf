# Highly available site-to-site VPN between Azure and Google Cloud, with BGP.
# Two tunnels: each Google gateway interface connects to one of the two Azure gateway addresses.
# Destroy this stack before azure-source, because the Azure gateway sits inside that network.

data "azurerm_resource_group" "this" {
  name = var.resource_group
}

data "azurerm_subnet" "gateway" {
  name                 = "GatewaySubnet"
  virtual_network_name = "vnet-shop"
  resource_group_name  = data.azurerm_resource_group.this.name
}

data "google_compute_network" "this" {
  name = "mig-vpc"
}

locals {
  rg       = data.azurerm_resource_group.this.name
  location = data.azurerm_resource_group.this.location
  tags     = { project = "azure-to-gcp-migration", managed_by = "terraform" }
}

# Created here and kept only in the private state, so nobody has to type or copy it.
resource "random_password" "shared_key" {
  count = 2

  length  = 40
  special = false
}

# ---------- Azure side ----------

resource "azurerm_public_ip" "vpn" {
  count = 2

  name                = "pip-vpn-${count.index}"
  resource_group_name = local.rg
  location            = local.location
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = local.tags
}

# Takes 30 to 45 minutes or more to create, and is billed for every hour it exists.
resource "azurerm_virtual_network_gateway" "this" {
  name                = "vpngw-shop"
  resource_group_name = local.rg
  location            = local.location
  type                = "Vpn"
  vpn_type            = "RouteBased"
  sku                 = "VpnGw1AZ"
  generation          = "Generation1"
  active_active       = true
  bgp_enabled         = true
  tags                = local.tags

  dynamic "ip_configuration" {
    for_each = range(2)

    content {
      name                          = "ipconfig-${ip_configuration.value}"
      public_ip_address_id          = azurerm_public_ip.vpn[ip_configuration.value].id
      private_ip_address_allocation = "Dynamic"
      subnet_id                     = data.azurerm_subnet.gateway.id
    }
  }

  bgp_settings {
    asn = var.azure_asn

    dynamic "peering_addresses" {
      for_each = range(2)

      content {
        ip_configuration_name = "ipconfig-${peering_addresses.value}"
        apipa_addresses       = [var.bgp_addresses[peering_addresses.value].azure]
      }
    }
  }
}

# How Azure sees the two Google gateway interfaces.
resource "azurerm_local_network_gateway" "gcp" {
  count = 2

  name                = "lng-gcp-${count.index}"
  resource_group_name = local.rg
  location            = local.location
  gateway_address     = google_compute_ha_vpn_gateway.this.vpn_interfaces[count.index].ip_address
  tags                = local.tags

  bgp_settings {
    asn                 = var.gcp_asn
    bgp_peering_address = var.bgp_addresses[count.index].gcp
  }
}

resource "azurerm_virtual_network_gateway_connection" "gcp" {
  count = 2

  name                       = "cn-to-gcp-${count.index}"
  resource_group_name        = local.rg
  location                   = local.location
  type                       = "IPsec"
  connection_protocol        = "IKEv2"
  virtual_network_gateway_id = azurerm_virtual_network_gateway.this.id
  local_network_gateway_id   = azurerm_local_network_gateway.gcp[count.index].id
  shared_key                 = random_password.shared_key[count.index].result
  bgp_enabled                = true
  tags                       = local.tags

  custom_bgp_addresses {
    primary   = var.bgp_addresses[0].azure
    secondary = var.bgp_addresses[1].azure
  }
}

# ---------- Google Cloud side ----------

resource "google_compute_ha_vpn_gateway" "this" {
  name    = "mig-ha-vpn"
  network = data.google_compute_network.this.id
  region  = var.region
}

resource "google_compute_external_vpn_gateway" "azure" {
  name            = "mig-azure-gateway"
  redundancy_type = "TWO_IPS_REDUNDANCY"
  description     = "The two public addresses of the Azure VPN gateway"

  dynamic "interface" {
    for_each = range(2)

    content {
      id         = interface.value
      ip_address = azurerm_public_ip.vpn[interface.value].ip_address
    }
  }
}

resource "google_compute_router" "vpn" {
  name    = "mig-vpn-router"
  network = data.google_compute_network.this.id
  region  = var.region

  bgp {
    asn               = var.gcp_asn
    advertise_mode    = "CUSTOM"
    advertised_groups = ["ALL_SUBNETS"]

    # Google's load balancer and health checks call the Azure web server from these ranges.
    advertised_ip_ranges {
      range = "130.211.0.0/22"
    }
    advertised_ip_ranges {
      range = "35.191.0.0/16"
    }
    # Cloud SQL (private services access), so that Azure can reply to the migration.
    advertised_ip_ranges {
      range = "10.60.0.0/20"
    }
  }
}

resource "google_compute_vpn_tunnel" "azure" {
  count = 2

  name                            = "mig-tunnel-${count.index}"
  region                          = var.region
  vpn_gateway                     = google_compute_ha_vpn_gateway.this.id
  vpn_gateway_interface           = count.index
  peer_external_gateway           = google_compute_external_vpn_gateway.azure.id
  peer_external_gateway_interface = count.index
  shared_secret                   = random_password.shared_key[count.index].result
  router                          = google_compute_router.vpn.id
  ike_version                     = 2

  # The Azure gateway must be ready before the tunnels try to connect.
  depends_on = [azurerm_virtual_network_gateway.this]
}

resource "google_compute_router_interface" "azure" {
  count = 2

  name       = "mig-if-${count.index}"
  router     = google_compute_router.vpn.name
  region     = var.region
  ip_range   = "${var.bgp_addresses[count.index].gcp}/30"
  vpn_tunnel = google_compute_vpn_tunnel.azure[count.index].name
}

resource "google_compute_router_peer" "azure" {
  count = 2

  name            = "mig-bgp-${count.index}"
  router          = google_compute_router.vpn.name
  region          = var.region
  interface       = google_compute_router_interface.azure[count.index].name
  peer_ip_address = var.bgp_addresses[count.index].azure
  peer_asn        = var.azure_asn
}
