data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# Web servers: Session Manager, pull images from ECR, read their two secrets.
resource "aws_iam_role" "web" {
  name               = "${var.name_prefix}-web-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "web_ssm" {
  role       = aws_iam_role.web.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "web_ecr" {
  role       = aws_iam_role.web.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

data "aws_iam_policy_document" "web_secrets" {
  statement {
    actions   = ["ssm:GetParameter"]
    resources = [aws_ssm_parameter.db_password.arn, aws_ssm_parameter.jwt_secret.arn, aws_ssm_parameter.image_tag.arn]
  }
}

resource "aws_iam_role_policy" "web_secrets" {
  name   = "read-app-secrets"
  role   = aws_iam_role.web.id
  policy = data.aws_iam_policy_document.web_secrets.json
}

resource "aws_iam_instance_profile" "web" {
  name = "${var.name_prefix}-web-profile"
  role = aws_iam_role.web.name
}

# Kafka host: Session Manager and the DB password (to create the databases).
resource "aws_iam_role" "kafka" {
  name               = "${var.name_prefix}-kafka-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "kafka_ssm" {
  role       = aws_iam_role.kafka.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

data "aws_iam_policy_document" "kafka_secrets" {
  statement {
    actions   = ["ssm:GetParameter"]
    resources = [aws_ssm_parameter.db_password.arn]
  }
}

resource "aws_iam_role_policy" "kafka_secrets" {
  name   = "read-db-password"
  role   = aws_iam_role.kafka.id
  policy = data.aws_iam_policy_document.kafka_secrets.json
}

resource "aws_iam_instance_profile" "kafka" {
  name = "${var.name_prefix}-kafka-profile"
  role = aws_iam_role.kafka.name
}
