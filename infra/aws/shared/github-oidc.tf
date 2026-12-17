# GitHub Actions -> AWS without stored keys (OIDC).
# GitHub signs a short-lived token for each workflow run; AWS trusts that token
# only for this repository and only for the listed branches, then hands out
# temporary credentials for the role below (valid ~1 hour).

variable "github_repo" {
  description = "owner/name of the GitHub repository allowed to deploy"
  type        = string
  default     = "xand1ex999/Microservices-Banking-Platform"
}

variable "github_branches" {
  description = "Branches whose workflow runs may assume the deploy role"
  type        = list(string)
  default     = ["main"]
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "github_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [for b in var.github_branches : "repo:${var.github_repo}:ref:refs/heads/${b}"]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name                 = "deployed-github-deploy"
  assume_role_policy   = data.aws_iam_policy_document.github_assume.json
  max_session_duration = 3600
}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region
}

data "aws_iam_policy_document" "github_deploy" {
  # Push images to our 4 repositories only.
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid = "EcrPush"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:DescribeImages",
      "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage",
    ]
    resources = [for r in aws_ecr_repository.service : r.arn]
  }

  # Rolling deploy: find web servers, take them out of / put them back into the ALB.
  statement {
    sid = "Discover"
    actions = [
      "ec2:DescribeInstances", "elasticloadbalancing:DescribeTargetGroups",
      "elasticloadbalancing:DescribeTargetHealth", "ssm:GetCommandInvocation",
    ]
    resources = ["*"]
  }
  statement {
    sid       = "AlbTargets"
    actions   = ["elasticloadbalancing:DeregisterTargets", "elasticloadbalancing:RegisterTargets"]
    resources = ["arn:aws:elasticloadbalancing:${local.region}:${local.account_id}:targetgroup/deployed-*/*"]
  }

  # Run shell commands through SSM, only on instances of this project.
  statement {
    sid       = "SsmRunDocument"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:aws:ssm:${local.region}::document/AWS-RunShellScript"]
  }
  statement {
    sid       = "SsmRunOnProjectInstances"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:aws:ec2:${local.region}:${local.account_id}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = ["deployed"]
    }
  }

  # Remember which version is live, so a replaced server boots the same version.
  statement {
    sid       = "ReleaseTag"
    actions   = ["ssm:PutParameter", "ssm:GetParameter"]
    resources = ["arn:aws:ssm:${local.region}:${local.account_id}:parameter/deployed-*/image-tag"]
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "build-and-deploy"
  role   = aws_iam_role.github_deploy.id
  policy = data.aws_iam_policy_document.github_deploy.json
}

output "github_deploy_role_arn" {
  value = aws_iam_role.github_deploy.arn
}
