# The web tier on Cloud Run, behind the same load balancer. The service itself is deployed by
# scripts/cloudrun-web.sh. A serverless backend has no health check of its own.

resource "google_compute_region_network_endpoint_group" "run_web" {
  name                  = "mig-run-web"
  region                = var.region
  network_endpoint_type = "SERVERLESS"

  cloud_run {
    service = "shop-web"
  }
}

resource "google_compute_backend_service" "run_web" {
  name                  = "mig-run-web"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  protocol              = "HTTPS"
  security_policy       = var.enable_cloud_armor ? google_compute_security_policy.shop[0].id : null

  backend {
    group = google_compute_region_network_endpoint_group.run_web.id
  }
}
