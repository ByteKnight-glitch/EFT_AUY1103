output "name_prefix" {
  description = "Prefijo estandarizado de nombres para el ambiente."
  value       = local.base_name
}

output "static_alb_dns" {
  description = "DNS público del ALB del sitio estático."
  value       = module.alb_static.dns_name
}

output "backend_alb_dns" {
  description = "DNS público del ALB de backends."
  value       = module.alb_backend.dns_name
}

output "rds_endpoint" {
  description = "Endpoint de la base de datos RDS."
  value       = aws_db_instance.main.endpoint
}

output "rds_password" {
  description = "Contraseña generada para RDS."
  value       = random_password.db.result
  sensitive   = true
}

output "backend_ids" {
  description = "IDs de las instancias backend."
  value       = { for key, instance in module.backends : key => instance.id }
}

output "backend_instance_ids_list" {
  description = "Lista de IDs de instancias backend obtenida con values()."
  value       = values(module.backends)[*].id
}

output "used_azs" {
  description = "Zonas de disponibilidad utilizadas."
  value       = local.azs
}

output "az_public_subnets_map" {
  description = "Asociación entre zonas de disponibilidad y subredes públicas con zipmap()."
  value       = local.az_public_subnet_map
}

output "public_subnet_gateways" {
  description = "Primer host (gateway) de cada subred pública calculado con cidrhost()."
  value       = local.public_subnet_gateways
}

output "vpc_netmask" {
  description = "Máscara de red de la VPC calculada con cidrnetmask()."
  value       = local.vpc_netmask
}

output "student_public_ip" {
  description = "IP pública detectada por el provider HTTP."
  value       = local.student_ip
}

output "selected_region" {
  description = "Región AWS seleccionada para el ambiente actual."
  value       = local.selected_region
}

output "ec2_instance_type" {
  description = "Tipo de instancia EC2 seleccionado para el ambiente actual."
  value       = local.instance_type
}

output "db_instance_class" {
  description = "Clase de instancia RDS seleccionada para el ambiente actual."
  value       = local.db_instance_class
}

output "security_policy_summary" {
  description = "Política de seguridad aplicada al ambiente actual."
  value       = local.security_policy
}

output "alerts_topic_arn" {
  description = "ARN del topic SNS de alertas."
  value       = aws_sns_topic.alerts.arn
}

output "rds_cpu_alarm_name" {
  description = "Nombre de la alarma CloudWatch para CPU de RDS."
  value       = aws_cloudwatch_metric_alarm.rds_cpu.alarm_name
}

output "ssm_parameter_names" {
  description = "Nombres de los parámetros SSM creados para la configuración de la aplicación."
  value       = values(aws_ssm_parameter.app_config)[*].name
}

# Outputs condicionales (IE 5.2.2) y expresiones for con filtro (IE 5.5.2)
output "nat_gateway_public_ips" {
  description = "IPs públicas del NAT Gateway (habilitado según configuración del ambiente)."
  value       = local.enable_nat_gateway ? module.vpc.nat_public_ips : []
}

output "audit_log_group_arn" {
  description = "ARN del grupo de logs de auditoría en CloudWatch (habilitado en staging y prod)."
  value       = local.enable_audit_logs ? aws_cloudwatch_log_group.audit[0].arn : "No aplica en este ambiente"
}

output "static_site_ssh_command" {
  description = "Comando SSH hacia el servidor estático (según política de seguridad del ambiente)."
  value       = local.security_policy.allow_ssh_admin ? format("ssh -i %s.pem ubuntu@%s", var.key_name, module.static_site.public_ip) : "SSH deshabilitado por política de seguridad en este ambiente"
}

output "rds_final_snapshot_identifier" {
  description = "Identificador del snapshot final de RDS cuando aplica según la condición compuesta."
  value       = local.rds_skip_final_snapshot ? "Sin snapshot final (skip_final_snapshot = true)" : format("%s-rds-final", local.base_name)
}

output "active_admin_rules" {
  description = "Lista de reglas de ingreso EC2 activas para el ambiente actual."
  value = [
    for rule_name, rule in local.ec2_cidr_ingress_rules :
    format("%s (puerto %d -> %s)", rule_name, rule.from_port, rule.cidr_ipv4)
  ]
}

output "environment_parameters_summary" {
  description = "Resumen JSON de los parámetros calculados para el ambiente actual."
  value = jsonencode({
    environment             = local.common_tags["Environment"]
    region                  = local.selected_region
    team_members            = local.formatted_team_members
    prefix                  = local.base_name
    docker_backends         = local.backend_count
    instance_type           = local.instance_type
    db_instance_class       = local.db_instance_class
    availability_zones      = length(local.azs)
    data_subnets_created    = var.crear_subred_datos
    nat_gateway             = local.enable_nat_gateway
    audit_logs_enabled      = local.enable_audit_logs
    alerts_topic_arn        = aws_sns_topic.alerts.arn
    rds_allocated_storage   = aws_db_instance.main.allocated_storage
    rds_multi_az            = aws_db_instance.main.multi_az
    rds_backup_retention    = aws_db_instance.main.backup_retention_period
    rds_skip_final_snapshot = aws_db_instance.main.skip_final_snapshot
    rds_deletion_protection = aws_db_instance.main.deletion_protection
    security_policy         = local.security_policy
  })
}
