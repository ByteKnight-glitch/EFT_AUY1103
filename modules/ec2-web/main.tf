# Módulo local mínimo: solo lo que este proyecto necesita.
# Incluye bloques precondition y postcondition (IE 5.3.1).

resource "aws_instance" "this" {
  ami                         = var.ami
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = var.security_group_ids # no "security_groups": ese es de EC2-Classic
  associate_public_ip_address = true                   # la VPC en dev/qa no tiene NAT
  iam_instance_profile        = var.iam_instance_profile
  key_name                    = var.key_name

  user_data                   = var.user_data
  user_data_replace_on_change = true # cambiar el script recrea la instancia

  metadata_options {
    http_tokens = "required" # IMDSv2
  }

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  lifecycle {
    precondition {
      condition     = can(regex("^ami-[0-9a-f]+$", var.ami)) && length(var.security_group_ids) >= 1
      error_message = "La instancia EC2 requiere un ID de AMI válido (ami-...) y al menos un Security Group asociado."
    }

    postcondition {
      condition     = self.private_ip != ""
      error_message = "La instancia EC2 debe obtener una dirección IP privada válida dentro de la subred."
    }
  }

  tags = merge(var.tags, { Name = var.name })
}
