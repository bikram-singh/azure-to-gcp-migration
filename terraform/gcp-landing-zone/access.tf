# Access for people is granted to groups only, never to individual users.
# The groups and their members are managed in Cloud Identity.
# Every role listed here must also be allowed by the condition in bootstrap/gcp.sh (limit: 10 roles).

locals {
  group_roles = {
    shop-admins = [
      "roles/compute.instanceAdmin.v1",
      "roles/iap.tunnelResourceAccessor",
      "roles/cloudsql.admin",
      "roles/logging.viewer",
      "roles/monitoring.editor",
    ]
    shop-viewers = [
      "roles/compute.viewer",
      "roles/cloudsql.viewer",
      "roles/logging.viewer",
      "roles/monitoring.viewer",
    ]
  }

  group_bindings = merge([
    for group, roles in local.group_roles : {
      for role in roles : "${group} ${role}" => { group = group, role = role }
    }
  ]...)
}

resource "google_project_iam_member" "group" {
  for_each = local.group_bindings

  project = var.project_id
  role    = each.value.role
  member  = "group:${each.value.group}@${var.identity_domain}"
}
