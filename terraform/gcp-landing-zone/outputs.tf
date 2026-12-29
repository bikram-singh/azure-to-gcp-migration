output "network" {
  value = google_compute_network.this.name
}

output "subnets" {
  value = { for k, s in google_compute_subnetwork.this : k => s.ip_cidr_range }
}

output "vm_service_accounts" {
  value = { for k, s in google_service_account.vm : k => s.email }
}
