resource "aws_instance" "web" {
  count = 2

  ami                         = "ami-alpine"
  instance_type               = "t3.micro"
  subnet_id                   = count.index == 0 ? aws_subnet.public_a.id : aws_subnet.public_b.id
  vpc_security_group_ids      = [aws_security_group.web.id]
  user_data_replace_on_change = true

  user_data = <<-EOF
    #!/bin/sh
    apk add --no-cache nginx
    mkdir -p /run/nginx /var/www/app
    echo "Hello from web-${count.index + 1}" > /var/www/app/index.html
    printf 'server {\n  listen 80;\n  root /var/www/app;\n}\n' > /etc/nginx/http.d/default.conf
    nginx
  EOF

  tags = {
    Name = "deployed-local-web-${count.index + 1}"
  }
}
