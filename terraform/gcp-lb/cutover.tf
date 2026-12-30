# ---------- Fixed private addresses for the migrated servers ----------
# Reserved before the cut-over, so that DNS and the load balancer are ready in advance.

data "google_compute_subnetwork" "web" {
  name   = "mig-web"
  region = var.region
}

data "google_compute_subnetwork" "app" {
  name   = "mig-app"
  region = var.region
}

resource "google_compute_address" "web" {
  name         = "mig-vm-web-ip"
  region       = var.region
  subnetwork   = data.google_compute_subnetwork.web.id
  address_type = "INTERNAL"
  address      = "10.50.0.10"
}

resource "google_compute_address" "app" {
  name         = "mig-vm-app-ip"
  region       = var.region
  subnetwork   = data.google_compute_subnetwork.app.id
  address_type = "INTERNAL"
  address      = "10.50.1.10"
}

# ---------- Backend: the migrated web server in Google Cloud ----------

resource "google_compute_network_endpoint_group" "gcp_web" {
  name                  = "mig-gcp-web"
  network               = data.google_compute_network.this.id
  subnetwork            = data.google_compute_subnetwork.web.id
  network_endpoint_type = "GCE_VM_IP_PORT"
  zone                  = var.zone
  default_port          = 80
}

resource "google_compute_network_endpoint" "gcp_web" {
  count = local.gcp_web_ready ? 1 : 0

  network_endpoint_group = google_compute_network_endpoint_group.gcp_web.name
  zone                   = var.zone
  instance               = "vm-web"
  ip_address             = google_compute_address.web.address
  port                   = 80
}

resource "google_compute_backend_service" "gcp_web" {
  name                  = "mig-gcp-web"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  protocol              = "HTTP"
  timeout_sec           = 30
  health_checks         = [google_compute_health_check.web.id]
  security_policy       = var.enable_cloud_armor ? google_compute_security_policy.shop[0].id : null

  backend {
    group                 = google_compute_network_endpoint_group.gcp_web.id
    balancing_mode        = "RATE"
    max_rate_per_endpoint = 100
  }
}
