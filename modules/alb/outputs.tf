output "dns_name" {
  description = "DNS público del ALB"
  value       = aws_lb.this.dns_name
}

output "arn" {
  description = "ARN del ALB"
  value       = aws_lb.this.arn
}

output "security_group_id" {
  description = "SG del ALB (para referenciarlo desde el SG de las instancias)"
  value       = aws_security_group.alb.id
}

output "target_group_arn" {
  description = "ARN del target group"
  value       = aws_lb_target_group.this.arn
}

output "arn_suffix" {
  description = "Sufijo ARN utilizado como identificador de origen."
  value       = aws_lb.this.arn_suffix
}
