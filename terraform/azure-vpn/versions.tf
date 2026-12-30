terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    google = {
      source  = "hashicorp/google"
      version = "~> 6.14"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # The bucket and prefix are passed at init time.
  backend "gcs" {}
}

provider "azurerm" {
  features {}

  # The identity has rights on one resource group only, so it cannot register providers.
  resource_provider_registrations = "none"
}

provider "google" {
  project = var.project_id
  region  = var.region

  default_labels = {
    project    = "azure-to-gcp-migration"
    managed_by = "terraform"
  }
}
