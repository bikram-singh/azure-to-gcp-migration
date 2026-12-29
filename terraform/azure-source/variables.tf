variable "my_ip" {
  description = "The only public address allowed to reach the servers, as x.x.x.x/32."
  type        = string

  validation {
    condition     = can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}/32$", var.my_ip))
    error_message = "my_ip must be one address ending in /32."
  }
}

variable "resource_group" {
  description = "Created by bootstrap/azure.sh."
  type        = string
  default     = "rg-shop-azure"
}

variable "internal_zone" {
  description = "Private DNS zone. Google Cloud uses the same name, so migrated servers need no change."
  type        = string
  default     = "shopdemo.internal"
}

variable "gcp_bucket" {
  description = "Cloud Storage bucket the web server reads pictures from after it is copied to Google Cloud."
  type        = string
  default     = "azure-to-gcp-mig-pictures"
}

variable "zone" {
  description = "The only zone where this subscription may create the chosen sizes."
  type        = string
  default     = "3"
}

variable "web_size" {
  type    = string
  default = "Standard_B2ts_v2"
}

variable "app_size" {
  type    = string
  default = "Standard_B2s_v2"
}

variable "db_size" {
  description = "PostgreSQL size. The Burstable sizes B1ms and B2s were refused with SkuNotAvailable in Central India."
  type        = string
  default     = "GP_Standard_D2ds_v5"
}

variable "odbc_url" {
  type    = string
  default = "https://github.com/postgresql-interfaces/psqlodbc/releases/download/REL-17_00_0007/psqlodbc_x64.msi"
}

variable "odbc_sha256" {
  type    = string
  default = "13AD522BE4213221DC81E99FD44A9A06883BC42D5605F714D05609B47B966410"
}
