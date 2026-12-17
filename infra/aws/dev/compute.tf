data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

data "aws_caller_identity" "current" {}

locals {
  ecr_registry = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.region}.amazonaws.com"
  kafka_ip     = cidrhost(aws_subnet.private[0].cidr_block, 10)
}

resource "aws_instance" "kafka" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.kafka_instance_type
  subnet_id                   = aws_subnet.private[0].id
  private_ip                  = local.kafka_ip
  vpc_security_group_ids      = [aws_security_group.kafka.id]
  iam_instance_profile        = aws_iam_instance_profile.kafka.name
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  user_data = templatefile("${path.module}/templates/kafka.sh.tftpl", {
    region            = var.region
    kafka_ip          = local.kafka_ip
    db_host           = aws_db_instance.main.address
    db_password_param = aws_ssm_parameter.db_password.name
    init_script       = file("${path.module}/../../postgres/init/01_create_databases.sh")
  })

  tags = {
    Name = "${var.name_prefix}-kafka"
  }

  depends_on = [aws_route.private_internet, aws_route_table_association.private]
}

# The version currently live on the web servers. Terraform sets the first value;
# after that the CI/CD pipeline owns it, so a server replaced later boots the same
# version that is already running instead of the stale value in variables.tf.
resource "aws_ssm_parameter" "image_tag" {
  name  = "/${var.name_prefix}/image-tag"
  type  = "String"
  value = var.image_tag

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_instance" "web" {
  count = var.web_count

  ami                         = data.aws_ami.al2023.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.private[count.index % 2].id
  vpc_security_group_ids      = [aws_security_group.web.id]
  iam_instance_profile        = aws_iam_instance_profile.web.name
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  user_data = templatefile("${path.module}/templates/web.sh.tftpl", {
    region            = var.region
    registry          = local.ecr_registry
    image_tag_param   = aws_ssm_parameter.image_tag.name
    kafka_ip          = local.kafka_ip
    db_host           = aws_db_instance.main.address
    db_password_param = aws_ssm_parameter.db_password.name
    jwt_secret_param  = aws_ssm_parameter.jwt_secret.name
  })

  tags = {
    Name = "${var.name_prefix}-web-${count.index + 1}"
  }

  depends_on = [aws_route.private_internet, aws_route_table_association.private]
}
