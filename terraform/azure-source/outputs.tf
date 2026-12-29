output "network" {
  value = azurerm_virtual_network.this.name
}

output "subnets" {
  value = { for k, s in azurerm_subnet.vm : k => s.address_prefixes[0] }
}

output "web_public_ip" {
  value = azurerm_public_ip.vm["web"].ip_address
}

output "pictures_account" {
  value = local.storage_account
}
