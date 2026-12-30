# The public front door: a global HTTPS load balancer for shop.gcpcloudhub.in.
# For now it sends every visitor over the VPN to the web server in Azure (a hybrid network endpoint group).

data "google_compute_network" "this" {
  name = "mig-vpc"
}

resource "google_compute_global_address" "shop" {
  name = "mig-shop-ip"
}

# ---------- Backend: the Azure web server, reached on its private address ----------

resource "google_compute_network_endpoint_group" "azure_web" {
  name                  = "mig-azure-web"
  network               = data.google_compute_network.this.id
  network_endpoint_type = "NON_GCP_PRIVATE_IP_PORT"
  zone                  = var.zone
  default_port          = 80
}

resource "google_compute_network_endpoint" "azure_web" {
  network_endpoint_group = google_compute_network_endpoint_group.azure_web.name
  zone                   = var.zone
  ip_address             = var.azure_web_ip
  port                   = 80
}

resource "google_compute_health_check" "web" {
  name = "mig-web-health"

  http_health_check {
    request_path       = "/healthz"
    port_specification = "USE_SERVING_PORT"
  }
}

# Only one public address may open the shop while it is being migrated.
# Off by default: a new project can have a Cloud Armor quota of zero. The web server then
# enforces the same rule (scripts/shop-access.sh).
resource "google_compute_security_policy" "shop" {
  count = var.enable_cloud_armor ? 1 : 0

  name        = "mig-shop-access"
  description = "Allow the owner only"

  rule {
    action   = "allow"
    priority = 1000

    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = [var.my_ip]
      }
    }
  }

  rule {
    action   = "deny(403)"
    priority = 2147483647

    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
  }
}

resource "google_compute_backend_service" "azure_web" {
  name                  = "mig-azure-web"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  protocol              = "HTTP"
  timeout_sec           = 30
  health_checks         = [google_compute_health_check.web.id]
  security_policy       = var.enable_cloud_armor ? google_compute_security_policy.shop[0].id : null

  backend {
    group                 = google_compute_network_endpoint_group.azure_web.id
    balancing_mode        = "RATE"
    max_rate_per_endpoint = 100
  }
}

# ---------- HTTPS front end ----------

resource "google_compute_url_map" "shop" {
  name = "mig-shop"

  # Visitors are split between Azure and Google Cloud by the weight in traffic.tf.
  default_route_action {
    weighted_backend_services {
      backend_service = google_compute_backend_service.azure_web.id
      weight          = 100 - local.gcp_web_weight
    }
    weighted_backend_services {
      backend_service = google_compute_backend_service.gcp_web.id
      weight          = local.gcp_web_weight - local.cloud_run_weight
    }
    weighted_backend_services {
      backend_service = google_compute_backend_service.run_web.id
      weight          = local.cloud_run_weight
    }
  }
}

# Google issues and renews the certificate. It becomes active after the DNS record points here.
resource "google_compute_managed_ssl_certificate" "shop" {
  name = "mig-shop-cert"

  managed {
    domains = [var.domain]
  }
}

resource "google_compute_target_https_proxy" "shop" {
  name             = "mig-shop-https"
  url_map          = google_compute_url_map.shop.id
  ssl_certificates = [google_compute_managed_ssl_certificate.shop.id]
}

resource "google_compute_global_forwarding_rule" "https" {
  name                  = "mig-shop-443"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.shop.id
  port_range            = "443"
  target                = google_compute_target_https_proxy.shop.id
}

# ---------- HTTP is redirected to HTTPS ----------

resource "google_compute_url_map" "redirect" {
  name = "mig-shop-redirect"

  default_url_redirect {
    https_redirect = true
    strip_query    = false
  }
}

resource "google_compute_target_http_proxy" "redirect" {
  name    = "mig-shop-http"
  url_map = google_compute_url_map.redirect.id
}

resource "google_compute_global_forwarding_rule" "http" {
  name                  = "mig-shop-80"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  ip_address            = google_compute_global_address.shop.id
  port_range            = "80"
  target                = google_compute_target_http_proxy.redirect.id
}
