output "azure_gateway_addresses" {
  value = azurerm_public_ip.vpn[*].ip_address
}

output "google_gateway_addresses" {
  value = google_compute_ha_vpn_gateway.this.vpn_interfaces[*].ip_address
}
