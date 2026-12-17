terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "s3" {
    bucket       = "deployed-tfstate-025540956906"
    key          = "dev/terraform.tfstate"
    region       = "eu-west-2"
    profile      = "deployed"
    encrypt      = true
    use_lockfile = true
  }
}
