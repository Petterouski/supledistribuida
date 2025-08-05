cat > terraform.tfvars << EOF
aws_region = "us-west-2"
instance_type = "t2.micro"
key_name = "claves-clientes"
environment = "production"
project_name = "microservices-platform"

microservices = [
  "auth",
  "user", 
  "product",
  "order",
  "payment"
]

min_instance_count = 2
max_instance_count = 4
desired_instance_count = 2
EOF