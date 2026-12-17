variable "name" {
  type        = string
  description = "Prefijo para el ALB, el security group y el target group"
}

variable "vpc_id" {
  type        = string
  description = "VPC del balanceador"
}

variable "subnet_ids" {
  type        = list(string)
  description = "Subredes públicas (mínimo 2 zonas distintas)"

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "Un ALB necesita subredes en al menos 2 zonas de disponibilidad."
  }
}

variable "allowed_cidr" {
  type        = string
  description = "CIDR que puede llegar al ALB"
  default     = "0.0.0.0/0"
}

variable "ingress_rules" {
  type = map(object({
    port = number
    cidr = string
  }))
  description = "Reglas de ingreso al ALB."
}

variable "target_port" {
  type        = number
  description = "Puerto de las instancias"
  default     = 80
}

variable "health_check_path" {
  type        = string
  description = "Ruta que el target group consulta para saber si la instancia está sana"
  default     = "/"
}

variable "targets" {
  type        = map(string)
  description = "Instancias a registrar: nombre => id de instancia"
}

variable "tags" {
  type        = map(string)
  description = "Tags adicionales"
  default     = {}
}
