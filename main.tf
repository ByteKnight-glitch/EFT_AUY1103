data "aws_region" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}

data "http" "public_ip" {
  url = "https://checkip.amazonaws.com/"
}

resource "random_password" "db" {
  length           = 20
  special          = true
  override_special = "!#$%&*+-=?"
}

# Recurso condicional con count (IE 5.2.2 y IE 5.5.2):
# Solo se crea el grupo de logs de auditoría cuando el ambiente es prod.
resource "aws_cloudwatch_log_group" "prod_audit" {
  count             = local.is_prod ? 1 : 0
  name              = format("/aws/%s/auditoria", local.base_name)
  retention_in_days = lookup(local.environment_config, "backup_retention", 7)
  tags              = merge(local.common_tags, { Component = "prod-audit" })
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = local.base_name
  cidr = var.vpc_cidr

  azs             = local.azs
  public_subnets  = local.public_subnets
  private_subnets = local.private_subnets

  # NAT Gateway: No en dev/qa, Sí (uno solo) en prod usando condición sobre local.is_prod
  enable_nat_gateway   = local.is_prod
  single_nat_gateway   = true
  enable_dns_hostnames = true
  enable_dns_support   = true

  public_subnet_tags  = merge(local.common_tags, { Tier = "public" })
  private_subnet_tags = merge(local.common_tags, { Tier = "private" })
  tags                = local.common_tags
}

# En dev/qa (donde no hay NAT Gateway), agrega ruta hacia el Internet Gateway en la tabla de subredes de datos
# para que RDS (con publicly_accessible = true) sea alcanzable desde DBeaver en el PC del estudiante.
resource "aws_route" "rds_public_access" {
  count                  = !local.is_prod && var.crear_subred_datos ? 1 : 0
  route_table_id         = module.vpc.private_route_table_ids[0]
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = module.vpc.igw_id
}

resource "aws_security_group" "static" {
  name        = format("%s-static-sg", local.base_name)
  description = "Acceso HTTP al sitio desde su ALB y administracion condicional por ambiente"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "HTTP desde ALB static"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [module.alb_static.security_group_id]
  }

  dynamic "ingress" {
    for_each = {
      for rule_name, rule in local.ec2_security_rules :
      rule_name => rule if contains(rule.environments, local.normalized_environment)
    }
    content {
      description = ingress.value.description
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = "tcp"
      cidr_blocks = [ingress.value.cidr]
    }
  }

  egress {
    description = "Salida a Internet"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = format("%s-static-sg", local.base_name) })
}

resource "aws_security_group" "backends" {
  name        = format("%s-backends-sg", local.base_name)
  description = "Acceso HTTP a backends desde su ALB y administracion condicional por ambiente"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "HTTP desde ALB backend"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [module.alb_backend.security_group_id]
  }

  dynamic "ingress" {
    for_each = {
      for rule_name, rule in local.ec2_security_rules :
      rule_name => rule if contains(rule.environments, local.normalized_environment)
    }
    content {
      description = ingress.value.description
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = "tcp"
      cidr_blocks = [ingress.value.cidr]
    }
  }

  egress {
    description = "Salida para instalar Docker y ejecutar contenedores"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = format("%s-backends-sg", local.base_name) })
}

resource "aws_db_subnet_group" "rds" {
  name       = format("%s-rds", local.base_name)
  subnet_ids = var.crear_subred_datos ? module.vpc.private_subnets : module.vpc.public_subnets
  tags       = local.common_tags
}

resource "aws_security_group" "rds" {
  name        = format("%s-rds-sg", local.base_name)
  description = "Acceso a RDS desde servidores y equipo"
  vpc_id      = module.vpc.vpc_id

  dynamic "ingress" {
    for_each = {
      servers = {
        description     = "MySQL desde servidores backend"
        cidr_blocks     = []
        security_groups = [aws_security_group.backends.id]
      }
      workstation = {
        description     = "MySQL desde la IP publica del estudiante"
        cidr_blocks     = ["${local.student_ip}/32"]
        security_groups = []
      }
    }
    content {
      description     = ingress.value.description
      from_port       = 3306
      to_port         = 3306
      protocol        = "tcp"
      cidr_blocks     = ingress.value.cidr_blocks
      security_groups = ingress.value.security_groups
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = format("%s-rds-sg", local.base_name) })
}

resource "aws_db_instance" "main" {
  identifier             = format("%s-db", local.base_name)
  engine                 = "mysql"
  engine_version         = "8.0"
  instance_class         = var.db_instance_class
  allocated_storage      = local.rds_allocated_storage
  storage_type           = "gp3"
  db_name                = var.db_name
  username               = var.db_username
  password               = random_password.db.result
  port                   = 3306
  db_subnet_group_name   = aws_db_subnet_group.rds.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = true

  # Soporte para restaurar desde un snapshot en el ciclo de persistencia (IE 5.4.2)
  snapshot_identifier = var.snapshot_restauracion

  # RDS Multi-AZ con operador ternario (No en dev/qa, Sí en prod)
  multi_az = local.is_prod ? true : false

  # Retención de backups RDS (días) con lookup() en el mapa de configuración (1 en dev, 3 en qa, 7 en prod)
  backup_retention_period = lookup(local.environment_config, "backup_retention", 1)

  # skip_final_snapshot calculado con condición compuesta (||, !)
  skip_final_snapshot       = !(local.is_prod || local.normalized_environment == "qa" || var.conservar_datos)
  final_snapshot_identifier = !(local.is_prod || local.normalized_environment == "qa" || var.conservar_datos) ? null : format("%s-rds-final", local.base_name)

  # deletion_protection de RDS con operador ternario (false en dev/qa, true en prod)
  deletion_protection = local.is_prod ? true : false

  apply_immediately = true
  tags              = local.common_tags

  lifecycle {
    # Nota sobre prevent_destroy (IE 5.3.2):
    # prevent_destroy = true no admite expresiones dinámicas ni variables en Terraform (solo literales booleanos),
    # por lo que activarlo aquí bloquearía terraform destroy en el laboratorio de dev.
    # Por ello se delega la protección condicional por ambiente al atributo deletion_protection = local.is_prod ? true : false.
    # prevent_destroy = true

    precondition {
      condition     = local.instance_type_available_in_azs && length(var.crear_subred_datos ? local.private_subnets : local.public_subnets) >= 2
      error_message = "El tipo de instancia EC2 debe estar disponible en las zonas elegidas y RDS requiere al menos 2 subredes."
    }

    postcondition {
      condition     = self.port == 3306 && self.allocated_storage >= 20
      error_message = "La instancia RDS desplegada debe escuchar en el puerto 3306 y contar con al menos 20 GiB de almacenamiento."
    }
  }
}

module "static_site" {
  source = "./modules/ec2-web"

  name                 = format("%s-site", local.base_name)
  ami                  = data.aws_ami.ubuntu_24_04.id
  instance_type        = local.instance_type
  key_name             = var.key_name
  subnet_id            = module.vpc.public_subnets[0]
  security_group_ids   = [aws_security_group.static.id]
  iam_instance_profile = var.iam_instance_profile
  user_data = templatefile(local.user_data_template, {
    role          = "static"
    environment   = local.environment_upper
    owner         = local.formatted_team_members
    backend_id    = ""
    instance_type = local.instance_type
    azs           = join(", ", local.azs)
    metadata_json = jsonencode({
      prefix        = local.base_name
      environment   = local.environment_upper
      owner         = local.formatted_team_members
      backend_count = local.backend_count
    })
  })
  tags = merge(local.common_tags, { Component = "static-site" })
}

module "backends" {
  source   = "./modules/ec2-web"
  for_each = toset([for index in range(local.backend_count) : tostring(index + 1)])

  name                 = format("%s-backend-%s", local.base_name, each.key)
  ami                  = data.aws_ami.ubuntu_24_04.id
  instance_type        = local.instance_type
  key_name             = var.key_name
  subnet_id            = local.backend_subnet_by_instance[each.key]
  security_group_ids   = [aws_security_group.backends.id]
  iam_instance_profile = var.iam_instance_profile
  user_data = templatefile(local.user_data_template, {
    role          = "backend"
    environment   = local.environment_upper
    owner         = local.formatted_team_members
    backend_id    = each.key
    instance_type = local.instance_type
    azs           = join(", ", local.azs)
    metadata_json = jsonencode({
      prefix        = local.base_name
      environment   = local.environment_upper
      backend_id    = each.key
      instance_type = local.instance_type
    })
  })
  tags = merge(local.common_tags, { Component = "backend", Backend = each.key })
}

module "alb_static" {
  source = "./modules/alb"

  name          = format("%s-site", local.base_name)
  vpc_id        = module.vpc.vpc_id
  subnet_ids    = module.vpc.public_subnets
  targets       = { static = module.static_site.id }
  allowed_cidr  = "0.0.0.0/0"
  target_port   = 80
  ingress_rules = var.alb_ingress_rules
  tags          = merge(local.common_tags, { Component = "static-alb" })
}

module "alb_backend" {
  source = "./modules/alb"

  name          = format("%s-api", local.base_name)
  vpc_id        = module.vpc.vpc_id
  subnet_ids    = module.vpc.public_subnets
  targets       = { for key, instance in module.backends : key => instance.id }
  allowed_cidr  = "0.0.0.0/0"
  target_port   = 80
  ingress_rules = var.alb_ingress_rules
  tags          = merge(local.common_tags, { Component = "backend-alb" })
}
