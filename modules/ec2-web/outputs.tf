output "id" {
  description = "ID de la instancia"
  value       = aws_instance.this.id
}

output "availability_zone" {
  description = "Zona de disponibilidad"
  value       = aws_instance.this.availability_zone
}

output "private_ip" {
  description = "IP privada"
  value       = aws_instance.this.private_ip
}

output "public_ip" {
  description = "IP pública"
  value       = aws_instance.this.public_ip
}
