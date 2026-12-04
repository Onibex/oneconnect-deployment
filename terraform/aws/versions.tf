terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.95.0, < 6.0.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.36"
    }
    # helm 3.x changes the provider syntax; stay on 2.x
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.17"
    }
  }
}
