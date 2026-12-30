variable "project_id" {
  type    = string
  default = "azure-to-gcp-mig"

  validation {
    condition     = var.project_id == "azure-to-gcp-mig"
    error_message = "This stack is only for the azure-to-gcp-mig project."
  }
}

variable "region" {
  type    = string
  default = "asia-south1"
}

variable "zone" {
  type    = string
  default = "asia-south1-a"
}

variable "db_tier" {
  description = "Size of the Cloud SQL server: 1 vCPU and 3.75 GB."
  type        = string
  default     = "db-custom-1-3840"
}
