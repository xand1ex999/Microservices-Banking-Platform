output "alb_url" {
  value = "http://${aws_lb.main.dns_name}"
}

output "web_instance_ids" {
  value = aws_instance.web[*].id
}
