variable "region" {
  type    = string
  default = "eu-west-2"
}

variable "aws_profile" {
  type    = string
  default = "deployed"
}

variable "name_prefix" {
  type    = string
  default = "deployed-dev"
}

variable "instance_type" {
  description = "Web servers run 4 JVMs, so they need ~4 GB of RAM (Free plan only allows Free Tier types)"
  type        = string
  default     = "c7i-flex.large"
}

variable "kafka_instance_type" {
  type    = string
  default = "t3.small"
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "web_count" {
  type    = number
  default = 2
}

variable "image_tag" {
  description = "Git SHA of the images in ECR to run"
  type        = string
  default     = "942e643"
}

variable "budget_email" {
  type    = string
  default = ""
}
