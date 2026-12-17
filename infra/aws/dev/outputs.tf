output "alb_url" {
  value = "http://${aws_lb.main.dns_name}"
}

output "web_instance_ids" {
  value = aws_instance.web[*].id
}

output "kafka_instance_id" {
  value = aws_instance.kafka.id
}

output "db_endpoint" {
  value = aws_db_instance.main.address
}

output "target_group_arn" {
  value = aws_lb_target_group.web.arn
}
