# The target database: Cloud SQL for PostgreSQL with a private address only.
# Database Migration Service turns it into a replica of the Azure database until the cutover.

data "google_compute_network" "this" {
  name = "mig-vpc"
}

# Private services access: a range in our network for Google-managed services such as Cloud SQL.
# The VPN router in the azure-vpn stack advertises the same range to Azure.
resource "google_compute_global_address" "services" {
  name          = "mig-services-range"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  address       = "10.60.0.0"
  prefix_length = 20
  network       = data.google_compute_network.this.id
}

resource "google_service_networking_connection" "services" {
  network                 = data.google_compute_network.this.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.services.name]
}

# Without this, Cloud SQL does not learn the route to Azure that arrives over the VPN.
resource "google_compute_network_peering_routes_config" "services" {
  peering              = google_service_networking_connection.services.peering
  network              = data.google_compute_network.this.name
  export_custom_routes = true
  import_custom_routes = true
}

# A deleted Cloud SQL name cannot be used again for a while, so the name has a random end.
resource "random_id" "db" {
  byte_length = 3
}

resource "google_sql_database_instance" "this" {
  name             = "mig-pg-${random_id.db.hex}"
  region           = var.region
  database_version = "POSTGRES_16"

  # A demo that is destroyed afterwards. In production this stays on.
  deletion_protection = false

  settings {
    tier              = var.db_tier
    edition           = "ENTERPRISE"
    availability_type = "ZONAL"
    disk_type         = "PD_SSD"
    disk_size         = 10
    disk_autoresize   = true

    location_preference {
      zone = var.zone
    }

    ip_configuration {
      ipv4_enabled    = false
      private_network = data.google_compute_network.this.id
      ssl_mode        = "ENCRYPTED_ONLY"
    }

    backup_configuration {
      enabled                        = true
      point_in_time_recovery_enabled = true
    }

    database_flags {
      name  = "cloudsql.logical_decoding"
      value = "on"
    }

    database_flags {
      name  = "cloudsql.enable_pglogical"
      value = "on"
    }
  }

  # Database Migration Service changes these while the server is a replica.
  lifecycle {
    ignore_changes = [instance_type, master_instance_name, replica_configuration]
  }

  depends_on = [google_compute_network_peering_routes_config.services]
}
