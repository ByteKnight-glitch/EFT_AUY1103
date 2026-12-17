variable "name" {
  type        = string
  description = "Nombre del Security Group"
}

variable "description" {
  type        = string
  description = "Descripción del Security Group"
}

variable "vpc_id" {
  type        = string
  description = "ID de la VPC donde se creará el Security Group"
}

variable "ingress_cidr_rules" {
  type = map(object({
    description = string
    from_port   = number
    to_port     = number
    protocol    = optional(string, "tcp")
    cidr_ipv4   = string
  }))
  description = "Reglas de ingreso basadas en bloques CIDR IPv4"
  default     = {}
}

variable "ingress_sg_rules" {
  type = map(object({
    description              = string
    from_port                = number
    to_port                  = number
    protocol                 = optional(string, "tcp")
    source_security_group_id = string
  }))
  description = "Reglas de ingreso basadas en otro Security Group"
  default     = {}
}

variable "egress_rules" {
  type = map(object({
    description = string
    from_port   = optional(number)
    to_port     = optional(number)
    protocol    = optional(string, "-1")
    cidr_ipv4   = string
  }))
  description = "Reglas de salida basadas en bloques CIDR IPv4"
  default = {
    all = {
      description = "Salida a Internet"
      protocol    = "-1"
      cidr_ipv4   = "0.0.0.0/0"
    }
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags adicionales para el Security Group"
  default     = {}
}
