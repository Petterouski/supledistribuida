# variables.tf
variable "aws_region" {
  description = "AWS region where resources will be created"
  type        = string
  default     = "us-west-2"
}

variable "instance_type" {
  description = "EC2 instance type for microservices"
  type        = string
  default     = "t2.micro"
  validation {
    condition = contains(["t2.micro", "t2.small", "t2.medium", "t3.micro", "t3.small"], var.instance_type)
    error_message = "Instance type must be a valid AWS instance type for Academic accounts."
  }
}

variable "key_name" {
  description = "Name of the AWS key pair for EC2 instances"
  type        = string
  default     = "claves-clientes"
}

variable "microservices" {
  description = "List of microservices to deploy"
  type        = list(string)
  default     = ["auth", "user", "product", "order", "payment"]
  validation {
    condition = length(var.microservices) == 5
    error_message = "Must have exactly 5 microservices."
  }
}

variable "min_instance_count" {
  description = "Minimum number of instances per microservice"
  type        = number
  default     = 2
}

variable "max_instance_count" {
  description = "Maximum number of instances per microservice"
  type        = number
  default     = 4
}

variable "desired_instance_count" {
  description = "Desired number of instances per microservice"
  type        = number
  default     = 2
}

variable "vpc_cidr" {
  description = "CIDR block for VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "production"
}

variable "project_name" {
  description = "Name of the project"
  type        = string
  default     = "microservices-platform"
}