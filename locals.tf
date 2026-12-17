locals {
  normalized_environment = lower(trimspace(var.environment))
  is_prod                = local.normalized_environment == "prod"

  # Mapa de configuración por ambiente
  config_by_environment = {
    dev = {
      backend_count     = 2
      az_count          = 2
      backup_retention  = 1
      allocated_storage = 20
    }
    qa = {
      backend_count     = 3
      az_count          = 2
      backup_retention  = 3
      allocated_storage = 20
    }
    prod = {
      backend_count     = 4
      az_count          = 3
      backup_retention  = 7
      allocated_storage = 30
    }
  }

  # Mapa para lookup() con valor por defecto "t3.micro"
  instance_types_by_environment = {
    prod = "t3.small"
  }

  available_environments = keys(local.config_by_environment)
  environment_config     = lookup(local.config_by_environment, local.normalized_environment, local.config_by_environment["dev"])

  # Parámetros derivados con lookup() y coalesce()
  backend_count         = coalesce(var.backend_count, lookup(local.environment_config, "backend_count", 2))
  instance_type         = coalesce(var.instance_type, lookup(local.instance_types_by_environment, local.normalized_environment, "t3.micro"))
  az_count              = coalesce(var.cantidad_zonas, lookup(local.environment_config, "az_count", 2))
  rds_backup_retention  = lookup(local.environment_config, "backup_retention", 1)
  rds_allocated_storage = coalesce(var.db_allocated_storage, lookup(local.environment_config, "allocated_storage", 20))

  # Condición compuesta (||, !) para skip_final_snapshot de RDS:
  # En qa y prod siempre se toma snapshot final (skip_final_snapshot = false).
  # En dev depende de var.conservar_datos.
  rds_skip_final_snapshot = !(local.is_prod || local.normalized_environment == "qa" || var.conservar_datos)

  # Formateo de cadenas: integrantes con title() y join(), ambiente con upper(), prefijo con lower(), format(), replace() y substr()
  team_members_list = length(var.integrantes) > 0 ? distinct(var.integrantes) : split(",", var.owner)
  formatted_team_members = join(
    " - ",
    [for member in local.team_members_list : title(lower(trimspace(member)))]
  )

  environment_upper = upper(local.normalized_environment)

  raw_prefix = format(
    "%s-%s-%s",
    lower(trimspace(var.empresa)),
    lower(trimspace(var.proyecto)),
    local.normalized_environment
  )

  base_name = trimsuffix(
    substr(replace(local.raw_prefix, "/[^a-z0-9-]/", "-"), 0, 24),
    "-"
  )

  common_tags = {
    Owner       = local.formatted_team_members
    Environment = upper(local.normalized_environment)
    Project     = lower(trimspace(var.proyecto))
    Company     = lower(trimspace(var.empresa))
    Course      = upper(trimspace(var.asignatura))
  }

  # Selección de zonas de disponibilidad con slice() y cálculo de subredes con cidrsubnet(), cidrhost() y cidrnetmask()
  azs = slice(data.aws_availability_zones.available.names, 0, local.az_count)

  public_subnets = [
    for index in range(local.az_count) : cidrsubnet(var.vpc_cidr, 8, index)
  ]

  # Subredes privadas de datos controladas por var.crear_subred_datos
  private_subnets = var.crear_subred_datos ? [
    for index in range(local.az_count) : cidrsubnet(var.vpc_cidr, 8, index + 10)
  ] : []

  all_subnets            = flatten([local.public_subnets, local.private_subnets])
  concatenated_subnets   = concat(local.public_subnets, local.private_subnets)
  az_public_subnet_map   = zipmap(local.azs, local.public_subnets)
  public_subnet_gateways = [for subnet in local.public_subnets : cidrhost(subnet, 1)]
  vpc_netmask            = cidrnetmask(var.vpc_cidr)

  # Detección automática del nombre de archivo de plantilla user_data (.sh.tftpl o _sh.tftpl)
  user_data_template = fileexists("${path.module}/user_data.sh.tftpl") ? "${path.module}/user_data.sh.tftpl" : "${path.module}/user_data_sh.tftpl"

  # Reglas de seguridad con filtro por ambiente para bloque dynamic
  student_ip = try(trimspace(data.http.public_ip.response_body), "0.0.0.0")

  ec2_security_rules = merge(
    {
      student_ssh = {
        description  = "Regla de administracion SSH (puerto 22 desde la IP del estudiante)"
        port         = 22
        cidr         = "${local.student_ip}/32"
        environments = ["dev"]
      }
    },
    var.server_ingress_rules
  )
}
