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

variable "resource_group" {
  type    = string
  default = "rg-shop-azure"
}

variable "gcp_asn" {
  description = "BGP number of the Google Cloud Router."
  type        = number
  default     = 64514
}

variable "azure_asn" {
  description = "BGP number of the Azure VPN gateway."
  type        = number
  default     = 65515
}

# One entry per tunnel. Azure accepts custom BGP addresses only from 169.254.21.0 to 169.254.22.255.
variable "bgp_addresses" {
  type = list(object({
    azure = string
    gcp   = string
  }))
  default = [
    { azure = "169.254.21.1", gcp = "169.254.21.2" },
    { azure = "169.254.22.1", gcp = "169.254.22.2" },
  ]
}
