# main.tf
terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Provider configuration
provider "aws" {
  region = var.aws_region
  # Las credenciales se configurarán via environment variables o AWS CLI
}

# Variables
variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-west-2"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t2.micro"
}

variable "key_name" {
  description = "Name of the AWS key pair"
  type        = string
  default     = "claves-clientes"
}

variable "microservices" {
  description = "List of microservices"
  type        = list(string)
  default     = ["auth", "user", "product", "order", "payment"]
}

# Data sources
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}

# VPC
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "microservices-vpc"
  }
}

# Internet Gateway
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "microservices-igw"
  }
}

# Public Subnets (2 subnets para alta disponibilidad)
resource "aws_subnet" "public" {
  count = 2

  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.${count.index + 1}.0/24"
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "public-subnet-${count.index + 1}"
  }
}

# Route Table
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "public-rt"
  }
}

# Route Table Association
resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# Security Groups - uno para cada microservicio
resource "aws_security_group" "microservice" {
  count = length(var.microservices)

  name_prefix = "${var.microservices[count.index]}-sg-"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Application Port"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.microservices[count.index]}-security-group"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Security Group para Load Balancers
resource "aws_security_group" "elb" {
  count = length(var.microservices)

  name_prefix = "${var.microservices[count.index]}-elb-sg-"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.microservices[count.index]}-elb-security-group"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# User Data Script para inicializar las instancias
locals {
  user_data = base64encode(<<-EOF
    #!/bin/bash
    yum update -y
    yum install -y httpd
    systemctl start httpd
    systemctl enable httpd
    echo "<h1>Microservice: \${MICROSERVICE_NAME}</h1>" > /var/www/html/index.html
    echo "<p>Instance ID: $(curl -s http://169.254.169.254/latest/meta-data/instance-id)</p>" >> /var/www/html/index.html
    systemctl restart httpd
  EOF
  )
}

# Launch Templates para cada microservicio
resource "aws_launch_template" "microservice" {
  count = length(var.microservices)

  name_prefix   = "${var.microservices[count.index]}-lt-"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = var.instance_type
  key_name      = var.key_name

  vpc_security_group_ids = [aws_security_group.microservice[count.index].id]

  user_data = base64encode(<<-EOF
    #!/bin/bash
    yum update -y
    yum install -y httpd
    systemctl start httpd
    systemctl enable httpd
    echo "<h1>Microservice: ${var.microservices[count.index]}</h1>" > /var/www/html/index.html
    echo "<p>Instance ID: $(curl -s http://169.254.169.254/latest/meta-data/instance-id)</p>" >> /var/www/html/index.html
    echo "<p>Availability Zone: $(curl -s http://169.254.169.254/latest/meta-data/placement/availability-zone)</p>" >> /var/www/html/index.html
    systemctl restart httpd
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "${var.microservices[count.index]}-instance"
      Service = var.microservices[count.index]
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Classic Load Balancers para cada microservicio
resource "aws_elb" "microservice" {
  count = length(var.microservices)

  name            = "${var.microservices[count.index]}-elb"
  subnets         = aws_subnet.public[*].id
  security_groups = [aws_security_group.elb[count.index].id]

  listener {
    instance_port     = 80
    instance_protocol = "http"
    lb_port           = 80
    lb_protocol       = "http"
  }

  health_check {
    healthy_threshold   = 2
    unhealthy_threshold = 2
    timeout             = 5
    target              = "HTTP:80/"
    interval            = 30
  }

  cross_zone_load_balancing   = true
  idle_timeout                = 400
  connection_draining         = true
  connection_draining_timeout = 400

  tags = {
    Name = "${var.microservices[count.index]}-elb"
    Service = var.microservices[count.index]
  }
}

# Auto Scaling Groups para cada microservicio
resource "aws_autoscaling_group" "microservice" {
  count = length(var.microservices)

  name                = "${var.microservices[count.index]}-asg"
  vpc_zone_identifier = aws_subnet.public[*].id
  target_group_arns   = []
  load_balancers      = [aws_elb.microservice[count.index].name]
  health_check_type   = "ELB"
  health_check_grace_period = 300

  min_size         = 2
  max_size         = 4
  desired_capacity = 2

  launch_template {
    id      = aws_launch_template.microservice[count.index].id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "${var.microservices[count.index]}-asg-instance"
    propagate_at_launch = true
  }

  tag {
    key                 = "Service"
    value               = var.microservices[count.index]
    propagate_at_launch = true
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Auto Scaling Policies - Scale Up
resource "aws_autoscaling_policy" "scale_up" {
  count = length(var.microservices)

  name                   = "${var.microservices[count.index]}-scale-up"
  scaling_adjustment     = 1
  adjustment_type        = "ChangeInCapacity"
  cooldown               = 300
  autoscaling_group_name = aws_autoscaling_group.microservice[count.index].name
}

# Auto Scaling Policies - Scale Down
resource "aws_autoscaling_policy" "scale_down" {
  count = length(var.microservices)

  name                   = "${var.microservices[count.index]}-scale-down"
  scaling_adjustment     = -1
  adjustment_type        = "ChangeInCapacity"
  cooldown               = 300
  autoscaling_group_name = aws_autoscaling_group.microservice[count.index].name
}

# CloudWatch Alarms - High CPU
resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  count = length(var.microservices)

  alarm_name          = "${var.microservices[count.index]}-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = "120"
  statistic           = "Average"
  threshold           = "70"
  alarm_description   = "This metric monitors ec2 cpu utilization"
  alarm_actions       = [aws_autoscaling_policy.scale_up[count.index].arn]

  dimensions = {
    AutoScalingGroupName = aws_autoscaling_group.microservice[count.index].name
  }
}

# CloudWatch Alarms - Low CPU
resource "aws_cloudwatch_metric_alarm" "low_cpu" {
  count = length(var.microservices)

  alarm_name          = "${var.microservices[count.index]}-low-cpu"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = "120"
  statistic           = "Average"
  threshold           = "30"
  alarm_description   = "This metric monitors ec2 cpu utilization"
  alarm_actions       = [aws_autoscaling_policy.scale_down[count.index].arn]

  dimensions = {
    AutoScalingGroupName = aws_autoscaling_group.microservice[count.index].name
  }
}

# Outputs
output "vpc_id" {
  description = "ID of the VPC"
  value       = aws_vpc.main.id
}

output "load_balancer_dns_names" {
  description = "DNS names of the load balancers"
  value = {
    for i, service in var.microservices :
    service => aws_elb.microservice[i].dns_name
  }
}

output "load_balancer_urls" {
  description = "URLs of the load balancers"
  value = {
    for i, service in var.microservices :
    service => "http://${aws_elb.microservice[i].dns_name}"
  }
}

output "auto_scaling_group_names" {
  description = "Names of the Auto Scaling Groups"
  value = {
    for i, service in var.microservices :
    service => aws_autoscaling_group.microservice[i].name
  }
}