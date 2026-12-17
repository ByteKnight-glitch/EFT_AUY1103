# Fuentes de datos y valores derivados compartidos por dev, qa y prod.
# La red se crea en main.tf mediante el módulo público de VPC.

data "aws_ami" "ubuntu_24_04" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

data "aws_ec2_instance_type_offerings" "available_type" {
  location_type = "availability-zone"

  filter {
    name   = "instance-type"
    values = [local.instance_type]
  }

  filter {
    name   = "location"
    values = local.azs
  }
}

locals {
  backend_subnet_by_instance = {
    for index in range(local.backend_count) :
    tostring(index + 1) => module.vpc.public_subnets[index % length(module.vpc.public_subnets)]
  }

  instance_type_available_in_azs = length(
    setintersection(
      toset(local.azs),
      toset(data.aws_ec2_instance_type_offerings.available_type.locations)
    )
  ) > 0
}
