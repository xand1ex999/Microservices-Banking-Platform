output "alb_dns_name" {
  value = aws_lb.main.dns_name
}

output "web_private_ips" {
  value = aws_instance.web[*].private_ip
}