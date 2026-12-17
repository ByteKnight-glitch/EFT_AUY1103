variable "name" {
  type        = string
  description = "Nombre de la instancia (tag Name)"
}

variable "ami" {
  type        = string
  description = "ID de la AMI"
}

variable "key_name" {
  type        = string
  description = "Key pair EC2 para acceso SSH"
}

variable "instance_type" {
  type        = string
  description = "Tipo de instancia"
  default     = "t3.micro"
}

variable "subnet_id" {
  type        = string
  description = "Subred donde se crea la instancia"
}

variable "security_group_ids" {
  type        = list(string)
  description = "IDs de los security groups"
}

variable "user_data" {
  type        = string
  description = "Script de arranque (ya renderizado)"
  default     = null
}

variable "iam_instance_profile" {
  type        = string
  description = "Perfil IAM EXISTENTE (el Learner Lab no permite crear roles). null = sin perfil."
  default     = null
}

variable "tags" {
  type        = map(string)
  description = "Tags adicionales"
  default     = {}
}
