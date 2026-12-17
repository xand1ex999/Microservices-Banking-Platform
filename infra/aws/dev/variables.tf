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
  type    = string
  default = "t3.micro"
}

variable "web_count" {
  type    = number
  default = 2
}

variable "budget_email" {
  type    = string
  default = ""
}
