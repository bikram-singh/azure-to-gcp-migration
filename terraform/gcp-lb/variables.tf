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

variable "domain" {
  type    = string
  default = "shop.gcpcloudhub.in"
}

# The private address of the web server that is still in Azure.
variable "azure_web_ip" {
  type    = string
  default = "10.30.0.4"
}

variable "my_ip" {
  description = "The only public address allowed to open the website, as address/32."
  type        = string

  validation {
    condition     = can(cidrhost(var.my_ip, 0)) && endswith(var.my_ip, "/32")
    error_message = "Use one address followed by /32."
  }
}

variable "enable_cloud_armor" {
  description = "Set to true when the project has Cloud Armor quota."
  type        = bool
  default     = false
}
