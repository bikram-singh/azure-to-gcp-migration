# Landing zone for the migrated workloads: network, firewall, VM identities and private DNS.

resource "google_compute_network" "this" {
  name                            = "mig-vpc"
  auto_create_subnetworks         = false
  routing_mode                    = "GLOBAL"
  delete_default_routes_on_create = false
}

resource "google_compute_subnetwork" "this" {
  for_each = var.subnets

  name                     = "mig-${each.key}"
  network                  = google_compute_network.this.id
  region                   = var.region
  ip_cidr_range            = each.value
  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_MIN"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

# One identity per VM. Firewall rules use these identities instead of network tags,
# because a tag can be added by anyone who can edit a VM.
resource "google_service_account" "vm" {
  for_each = { web = "Migrated web tier (Linux)", app = "Migrated app tier (Windows)" }

  account_id   = "vm-${each.key}"
  display_name = each.value
}

resource "google_project_iam_member" "vm" {
  for_each = {
    for pair in setproduct(["web", "app"], ["roles/logging.logWriter", "roles/monitoring.metricWriter"]) :
    "${pair[0]}-${pair[1]}" => { sa = pair[0], role = pair[1] }
  }

  project = var.project_id
  role    = each.value.role
  member  = google_service_account.vm[each.value.sa].member
}

# Admin access only through Identity-Aware Proxy (35.235.240.0/20). No VM gets a public address.
resource "google_compute_firewall" "iap" {
  for_each = { web = "22", app = "3389" }

  name                    = "mig-allow-iap-${each.key}"
  network                 = google_compute_network.this.id
  description             = "Admin access through IAP"
  direction               = "INGRESS"
  source_ranges           = ["35.235.240.0/20"]
  target_service_accounts = [google_service_account.vm[each.key].email]

  allow {
    protocol = "tcp"
    ports    = [each.value]
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "web_to_app" {
  name                    = "mig-allow-web-to-app"
  network                 = google_compute_network.this.id
  description             = "HTTP from the web tier to the app tier"
  direction               = "INGRESS"
  source_service_accounts = [google_service_account.vm["web"].email]
  target_service_accounts = [google_service_account.vm["app"].email]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

# Cloud Run has no VM identity to match, so this rule uses the range of its own subnet.
resource "google_compute_firewall" "run_to_app" {
  name                    = "mig-allow-run-to-app"
  network                 = google_compute_network.this.id
  description             = "HTTP from the Cloud Run web container to the app tier"
  direction               = "INGRESS"
  source_ranges           = [var.subnets["run"]]
  target_service_accounts = [google_service_account.vm["app"].email]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

# The load balancer and its health checks reach the web server from these Google ranges.
resource "google_compute_firewall" "lb_to_web" {
  name                    = "mig-allow-lb-web"
  network                 = google_compute_network.this.id
  description             = "HTTP from the load balancer and health checks to the web tier"
  direction               = "INGRESS"
  source_ranges           = ["130.211.0.0/22", "35.191.0.0/16"]
  target_service_accounts = [google_service_account.vm["web"].email]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

# Everything else is already denied by default. This rule makes the denied traffic visible in the logs.
resource "google_compute_firewall" "deny_all" {
  name          = "mig-deny-all-ingress"
  network       = google_compute_network.this.id
  description   = "Log and deny all other inbound traffic"
  direction     = "INGRESS"
  priority      = 65534
  source_ranges = ["0.0.0.0/0"]

  deny {
    protocol = "all"
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_dns_managed_zone" "internal" {
  name        = "mig-internal"
  dns_name    = "${var.internal_zone}."
  description = "Private names for the migrated application"
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = google_compute_network.this.id
    }
  }
}

resource "google_compute_router" "nat" {
  count = var.enable_nat ? 1 : 0

  name    = "mig-nat-router"
  network = google_compute_network.this.id
  region  = var.region
}

resource "google_compute_router_nat" "nat" {
  count = var.enable_nat ? 1 : 0

  name                               = "mig-nat"
  router                             = google_compute_router.nat[0].name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  dynamic "subnetwork" {
    for_each = toset(["web", "app"])
    content {
      name                    = google_compute_subnetwork.this[subnetwork.key].id
      source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
    }
  }

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}
