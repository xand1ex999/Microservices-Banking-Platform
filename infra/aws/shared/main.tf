terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    bucket       = "deployed-tfstate-025540956906"
    key          = "shared/terraform.tfstate"
    region       = "eu-west-2"
    profile      = "deployed"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region  = "eu-west-2"
  profile = "deployed"

  default_tags {
    tags = {
      Project   = "deployed"
      ManagedBy = "terraform"
      Layer     = "shared"
    }
  }
}

locals {
  services = ["api-gateway", "auth-service", "banking-service", "notification-service"]
}

resource "aws_ecr_repository" "service" {
  for_each = toset(local.services)

  name                 = "deployed/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "service" {
  for_each   = aws_ecr_repository.service
  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep only the last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}

output "ecr_registry" {
  value = split("/", aws_ecr_repository.service["api-gateway"].repository_url)[0]
}

output "ecr_repository_urls" {
  value = { for name, repo in aws_ecr_repository.service : name => repo.repository_url }
}
