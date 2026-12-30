# The two source servers. Each has a public address for outbound downloads; inbound is
# limited by the security groups in network.tf to one address.

data "azurerm_client_config" "this" {}

# Created by bootstrap/azure.sh, which also gives it read access to the pictures.
data "azurerm_user_assigned_identity" "web" {
  name                = "id-shop-web"
  resource_group_name = local.rg
}

locals {
  suffix          = substr(replace(data.azurerm_client_config.this.subscription_id, "-", ""), 0, 12)
  storage_account = "shoppics${local.suffix}"
}

# Only the web server has a public address. The app server is reached on its private address, and
# the free subscription allows three public addresses per region (the VPN gateway needs two).
resource "azurerm_public_ip" "vm" {
  for_each = { for name, range in local.subnets : name => range if name == "web" }

  name                = "pip-${each.key}"
  resource_group_name = local.rg
  location            = local.location
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_network_interface" "vm" {
  for_each = local.subnets

  name                = "nic-${each.key}"
  resource_group_name = local.rg
  location            = local.location
  tags                = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.vm[each.key].id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = each.key == "web" ? azurerm_public_ip.vm["web"].id : null
  }
}

resource "azurerm_private_dns_a_record" "app" {
  name                = "app"
  zone_name           = azurerm_private_dns_zone.internal.name
  resource_group_name = local.rg
  ttl                 = 60
  records             = [azurerm_network_interface.vm["app"].private_ip_address]
}

# Azure needs a key or a password to create a Linux server. Nobody logs in with it in this demo.
resource "tls_private_key" "web" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "azurerm_linux_virtual_machine" "web" {
  name                  = "vm-web"
  resource_group_name   = local.rg
  location              = local.location
  zone                  = var.zone
  size                  = var.web_size
  admin_username        = "shopadmin"
  network_interface_ids = [azurerm_network_interface.vm["web"].id]
  tags                  = merge(local.tags, { migrate = "true" })

  admin_ssh_key {
    username   = "shopadmin"
    public_key = tls_private_key.web.public_key_openssh
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [data.azurerm_user_assigned_identity.web.id]
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  custom_data = base64gzip(templatefile("${path.module}/../../app/web/setup.sh.tftpl", {
    index_b64       = filebase64("${path.module}/../../app/web/index.template.html")
    detect_b64      = filebase64("${path.module}/../../app/web/detect-cloud.sh")
    pictures_b64    = filebase64("${path.module}/../../app/web/pictures.sh")
    unit_b64        = filebase64("${path.module}/../../app/web/shop-cloud.service")
    internal_zone   = var.internal_zone
    storage_account = local.storage_account
    gcp_bucket      = var.gcp_bucket
  }))

  depends_on = [azurerm_subnet_network_security_group_association.vm]
}

resource "random_password" "windows" {
  length      = 28
  special     = true
  min_lower   = 2
  min_upper   = 2
  min_numeric = 2
  min_special = 2
}

resource "azurerm_windows_virtual_machine" "app" {
  name                  = "vm-app"
  resource_group_name   = local.rg
  location              = local.location
  zone                  = var.zone
  size                  = var.app_size
  admin_username        = "shopadmin"
  admin_password        = random_password.windows.result
  network_interface_ids = [azurerm_network_interface.vm["app"].id]
  tags                  = merge(local.tags, { migrate = "true" })

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter-g2"
    version   = "latest"
  }

  # The setup script holds no password. The extension below passes it in an encrypted setting.
  custom_data = base64encode(templatefile("${path.module}/../../app/api/setup.ps1.tftpl", {
    internal_zone = var.internal_zone
    db_name       = azurerm_postgresql_flexible_server_database.orders.name
    admin_user    = azurerm_postgresql_flexible_server.this.administrator_login
    app_user      = "shopapp"
    odbc_url      = var.odbc_url
    odbc_sha256   = var.odbc_sha256
    schema_gz     = base64gzip(file("${path.module}/../../app/db/schema.sql"))
    api_gz        = base64gzip(file("${path.module}/../../app/api/api.ashx"))
  }))

  depends_on = [azurerm_subnet_network_security_group_association.vm]
}

resource "azurerm_virtual_machine_extension" "app_setup" {
  name                       = "app-setup"
  virtual_machine_id         = azurerm_windows_virtual_machine.app.id
  publisher                  = "Microsoft.Compute"
  type                       = "CustomScriptExtension"
  type_handler_version       = "1.10"
  auto_upgrade_minor_version = true
  tags                       = local.tags

  protected_settings = jsonencode({
    commandToExecute = "powershell -NoProfile -ExecutionPolicy Bypass -Command \"Copy-Item C:/AzureData/CustomData.bin C:/AzureData/setup.ps1 -Force; C:/AzureData/setup.ps1 -AdminPassword '${random_password.db_admin.result}'; exit $LASTEXITCODE\""
  })

  depends_on = [
    azurerm_private_dns_cname_record.db,
    azurerm_private_dns_zone_virtual_network_link.internal,
    azurerm_postgresql_flexible_server_database.orders,
  ]
}
