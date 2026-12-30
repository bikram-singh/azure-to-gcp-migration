variable "project_id" {
  type = string

  validation {
    condition     = var.project_id == "azure-to-gcp-mig"
    error_message = "This stack is only for the azure-to-gcp-mig project."
  }
}

variable "region" {
  type    = string
  default = "asia-south1"
}

variable "internal_zone" {
  description = "Private DNS zone. It has the same name as the zone in Azure, so the migrated VMs need no change."
  type        = string
  default     = "shopdemo.internal"
}

variable "subnets" {
  description = "Subnet name and range. All inside 10.50.0.0/20, and none overlap with Azure (10.30.0.0/16)."
  type        = map(string)
  default = {
    web = "10.50.0.0/24" # migrated Linux VM
    app = "10.50.1.0/24" # migrated Windows VM
    db  = "10.50.2.0/24" # private endpoint for Cloud SQL
    dms = "10.50.3.0/24" # Database Migration Service traffic to Azure
    run = "10.50.4.0/26" # Cloud Run web container, outbound into the VPC
  }
}

variable "enable_nat" {
  description = "Outbound internet for the migrated VMs. Off until there are VMs, because it is billed by the hour."
  type        = bool
  default     = false
}

variable "identity_domain" {
  description = "Cloud Identity domain that holds the access groups."
  type        = string
  default     = "gcpcloudhub.in"
}
