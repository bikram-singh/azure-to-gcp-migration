output "network" {
  value = azurerm_virtual_network.this.name
}

output "subnets" {
  value = { for k, s in azurerm_subnet.vm : k => s.address_prefixes[0] }
}
