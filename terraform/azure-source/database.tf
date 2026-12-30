# PostgreSQL with a private address only, ready for continuous replication to Cloud SQL.

resource "random_password" "db_admin" {
  length      = 28
  special     = false
  min_lower   = 2
  min_upper   = 2
  min_numeric = 2
}

resource "azurerm_private_dns_zone" "db" {
  name                = "shop.private.postgres.database.azure.com"
  resource_group_name = local.rg
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "db" {
  name                  = "link-vnet-shop-db"
  resource_group_name   = local.rg
  private_dns_zone_name = azurerm_private_dns_zone.db.name
  virtual_network_id    = azurerm_virtual_network.this.id
  tags                  = local.tags
}

resource "azurerm_postgresql_flexible_server" "this" {
  name                = "psql-shop-${local.suffix}"
  resource_group_name = local.rg
  location            = local.location
  version             = "16"
  sku_name            = var.db_size
  storage_mb          = 32768

  administrator_login    = "shopadmin"
  administrator_password = random_password.db_admin.result

  delegated_subnet_id           = azurerm_subnet.db.id
  private_dns_zone_id           = azurerm_private_dns_zone.db.id
  public_network_access_enabled = false
  backup_retention_days         = 7
  tags                          = local.tags

  # Azure chooses the zone. Do not move the server if it differs later.
  lifecycle {
    ignore_changes = [zone]
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.db]
}

# Settings for logical replication, which Database Migration Service uses.
# They are applied one after another, because the server accepts one change at a time.
resource "azurerm_postgresql_flexible_server_configuration" "extensions" {
  name      = "azure.extensions"
  server_id = azurerm_postgresql_flexible_server.this.id
  value     = "PGLOGICAL"
}

resource "azurerm_postgresql_flexible_server_configuration" "preload" {
  name      = "shared_preload_libraries"
  server_id = azurerm_postgresql_flexible_server.this.id
  value     = "pglogical"

  depends_on = [azurerm_postgresql_flexible_server_configuration.extensions]
}

resource "azurerm_postgresql_flexible_server_configuration" "wal_level" {
  name      = "wal_level"
  server_id = azurerm_postgresql_flexible_server.this.id
  value     = "logical"

  depends_on = [azurerm_postgresql_flexible_server_configuration.preload]
}

resource "azurerm_postgresql_flexible_server_configuration" "workers" {
  name      = "max_worker_processes"
  server_id = azurerm_postgresql_flexible_server.this.id
  value     = "16"

  depends_on = [azurerm_postgresql_flexible_server_configuration.wal_level]
}

resource "azurerm_postgresql_flexible_server_database" "orders" {
  name      = "orders"
  server_id = azurerm_postgresql_flexible_server.this.id

  depends_on = [azurerm_postgresql_flexible_server_configuration.workers]
}

# The app uses this short name. At the database cutover only the record changes.
resource "azurerm_private_dns_cname_record" "db" {
  name                = "db"
  zone_name           = azurerm_private_dns_zone.internal.name
  resource_group_name = local.rg
  ttl                 = 60
  record              = azurerm_postgresql_flexible_server.this.fqdn
}

# Database Migration Service keeps a long-running replication connection, which must not time out.
resource "azurerm_postgresql_flexible_server_configuration" "wal_sender_timeout" {
  name      = "wal_sender_timeout"
  server_id = azurerm_postgresql_flexible_server.this.id
  value     = "0"

  depends_on = [azurerm_postgresql_flexible_server_configuration.workers]
}
