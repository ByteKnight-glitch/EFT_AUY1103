variable "region" {
  type        = string
  description = "Región AWS opcional (por defecto se determina según el ambiente mediante region_by_environment)."
  default     = null
  nullable    = true

  validation {
    condition     = var.region == null ? true : can(regex("^[a-z]{2}-[a-z]+-[0-9]+$", trimspace(var.region)))
    error_message = "La región debe tener un formato válido de AWS (por ejemplo, us-east-1)."
  }
}

variable "region_by_environment" {
  type        = map(string)
  description = "Mapa de región AWS por ambiente de despliegue."
  default = {
    dev     = "us-east-1"
    qa      = "us-east-1"
    staging = "us-east-1"
    prod    = "us-east-1"
  }

  validation {
    condition = alltrue([
      for reg in values(var.region_by_environment) : can(regex("^[a-z]{2}-[a-z]+-[0-9]+$", trimspace(reg)))
    ])
    error_message = "Todas las regiones en region_by_environment deben tener un formato válido de AWS (ej. us-east-1)."
  }
}

variable "vpc_cidr" {
  type        = string
  description = "CIDR de la VPC."
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && tonumber(split("/", var.vpc_cidr)[1]) <= 20
    error_message = "vpc_cidr debe ser un bloque CIDR IPv4 válido con prefijo /20 o menor (ej. 10.0.0.0/16)."
  }
}

variable "cantidad_zonas" {
  type        = number
  description = "Cantidad de zonas de disponibilidad a utilizar en la VPC (entre 2 y 3)."
  default     = 2

  validation {
    condition     = var.cantidad_zonas >= 2 && var.cantidad_zonas <= 3 && floor(var.cantidad_zonas) == var.cantidad_zonas
    error_message = "cantidad_zonas debe ser un número entero entre 2 y 3."
  }
}

variable "crear_subred_datos" {
  type        = bool
  description = "Define si se crean las subredes privadas de datos en la VPC."
  default     = true
}

variable "empresa" {
  type        = string
  description = "Nombre de la empresa u organización para el prefijo de recursos."
  default     = "empresa"

  validation {
    condition     = can(regex("^[a-zA-Z0-9-]+$", trimspace(var.empresa)))
    error_message = "empresa solo debe contener letras, números o guiones."
  }
}

variable "proyecto" {
  type        = string
  description = "Nombre del proyecto."
  default     = "proyecto"

  validation {
    condition     = can(regex("^[a-zA-Z0-9-]{2,20}$", trimspace(var.proyecto)))
    error_message = "proyecto debe tener entre 2 y 20 caracteres alfanuméricos o guiones."
  }
}

variable "environment" {
  type        = string
  description = "Ambiente de despliegue (dev, qa, staging o prod)."
  default     = "dev"

  validation {
    condition     = contains(["dev", "qa", "staging", "prod"], lower(trimspace(var.environment)))
    error_message = "environment debe ser dev, qa, staging o prod."
  }
}

variable "conservar_datos" {
  type        = bool
  description = "Define si en el ambiente dev se debe generar snapshot final de RDS al destruir."
  default     = false
}

variable "snapshot_restauracion" {
  type        = string
  description = "Identificador opcional de un snapshot de RDS para restaurar la base de datos (ciclo de persistencia IE 5.4.2)."
  default     = null
  nullable    = true
}

variable "owner" {
  type        = string
  description = "Integrantes o propietarios del proyecto."
  default     = "ian rojas, felipe santibanez"
}

variable "integrantes" {
  type        = list(string)
  description = "Lista de integrantes del equipo para formatear con title() y join()."
  default     = ["ian rojas", "felipe santibanez"]
}

variable "asignatura" {
  type        = string
  description = "Código de la asignatura."
  default     = "AUY1103"
}

variable "instance_type" {
  type        = string
  description = "Tipo de instancia EC2 opcional (por defecto se determina por ambiente con lookup)."
  default     = null
  nullable    = true
}

variable "instance_types_by_environment" {
  type        = map(string)
  description = "Mapa de tipos de instancia EC2 parametrizados por ambiente."
  default = {
    dev     = "t3.micro"
    qa      = "t3.micro"
    staging = "t3.small"
    prod    = "t3.small"
  }

  validation {
    condition = alltrue([
      for itype in values(var.instance_types_by_environment) : can(regex("^[a-z][0-9][a-z0-9]*\\.[a-z0-9]+$", trimspace(itype)))
    ])
    error_message = "Cada tipo de instancia EC2 debe tener un formato válido (por ejemplo, t3.micro o t3.small)."
  }
}

variable "backend_count" {
  type        = number
  description = "Cantidad opcional de backends EC2 (por defecto se determina por ambiente con lookup)."
  default     = null
  nullable    = true

  validation {
    condition     = var.backend_count == null ? true : (var.backend_count >= 1 && var.backend_count <= 5 && tonumber(tostring(var.backend_count)) == floor(var.backend_count))
    error_message = "backend_count debe ser un entero entre 1 y 5."
  }
}

variable "db_username" {
  type        = string
  description = "Usuario administrador de RDS."
  default     = "adminuser"
  sensitive   = true

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{2,15}$", var.db_username))
    error_message = "db_username debe comenzar con una letra y tener entre 3 y 16 caracteres alfanuméricos."
  }
}

variable "db_name" {
  type        = string
  description = "Nombre de la base de datos."
  default     = "appdb"
}

variable "key_name" {
  type        = string
  description = "Nombre del key pair EC2 para acceso SSH."
  default     = "vockey"
}

variable "db_instance_class" {
  type        = string
  description = "Clase de instancia RDS opcional (por defecto se determina por ambiente con db_instance_classes_by_environment)."
  default     = null
  nullable    = true
}

variable "db_instance_classes_by_environment" {
  type        = map(string)
  description = "Mapa de clases de instancia RDS parametrizadas por ambiente."
  default = {
    dev     = "db.t3.micro"
    qa      = "db.t3.micro"
    staging = "db.t3.micro"
    prod    = "db.t3.small"
  }

  validation {
    condition = alltrue([
      for db_class in values(var.db_instance_classes_by_environment) : can(regex("^db\\.[a-z][0-9][a-z0-9]*\\.[a-z0-9]+$", trimspace(db_class)))
    ])
    error_message = "Cada clase de instancia RDS debe tener un formato válido (por ejemplo, db.t3.micro)."
  }
}

variable "db_allocated_storage" {
  type        = number
  description = "Almacenamiento inicial opcional de RDS en GiB (por defecto se obtiene del mapa por ambiente: 20 en dev/qa, 30 en prod)."
  default     = null
  nullable    = true

  validation {
    condition     = var.db_allocated_storage == null ? true : (tonumber(var.db_allocated_storage) >= 20 && tonumber(var.db_allocated_storage) <= 100)
    error_message = "db_allocated_storage debe estar entre 20 y 100 GiB."
  }
}

variable "iam_instance_profile" {
  type        = string
  description = "Perfil IAM existente opcional para EC2."
  default     = null
  nullable    = true
}

variable "alb_ingress_rules" {
  type = map(object({
    port = number
    cidr = string
  }))
  description = "Reglas de entrada de los ALB."
  default = {
    http = {
      port = 80
      cidr = "0.0.0.0/0"
    }
  }
}

variable "server_ingress_rules" {
  type = map(object({
    description  = string
    port         = number
    cidr         = string
    environments = optional(list(string), ["dev", "qa", "staging", "prod"])
  }))
  description = "Reglas de entrada adicionales de los servidores filtradas por ambiente."
  default     = {}
}

variable "security_policies_by_environment" {
  type = map(object({
    allow_ssh_admin            = bool
    allow_rds_from_workstation = bool
    rds_publicly_accessible    = bool
    alb_allowed_cidrs          = list(string)
  }))
  description = "Políticas de seguridad parametrizadas por ambiente."
  default = {
    dev = {
      allow_ssh_admin            = true
      allow_rds_from_workstation = true
      rds_publicly_accessible    = true
      alb_allowed_cidrs          = ["0.0.0.0/0"]
    }
    qa = {
      allow_ssh_admin            = true
      allow_rds_from_workstation = true
      rds_publicly_accessible    = true
      alb_allowed_cidrs          = ["0.0.0.0/0"]
    }
    staging = {
      allow_ssh_admin            = false
      allow_rds_from_workstation = false
      rds_publicly_accessible    = false
      alb_allowed_cidrs          = ["0.0.0.0/0"]
    }
    prod = {
      allow_ssh_admin            = false
      allow_rds_from_workstation = false
      rds_publicly_accessible    = false
      alb_allowed_cidrs          = ["0.0.0.0/0"]
    }
  }
}
