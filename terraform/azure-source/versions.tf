terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  # State is kept in the same Google Cloud Storage bucket as the Google Cloud stacks.
  backend "gcs" {}
}

provider "azurerm" {
  features {}

  # The identity has rights on one resource group only, so it cannot register providers.
  # bootstrap/azure.sh registers them.
  resource_provider_registrations = "none"
}
