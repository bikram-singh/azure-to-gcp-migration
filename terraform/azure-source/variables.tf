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
