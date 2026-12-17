terraform {
  required_version = ">= 1.9"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.0" }
    random = { source = "hashicorp/random", version = "~> 3.0" }
    http   = { source = "hashicorp/http", version = "~> 3.0" }
  }

  # Backend remoto S3 con bloqueo nativo (IE 2.3.1 / IE 2.3.2):
  # Descomentar y ejecutar `terraform init -backend-config=backend.hcl -migrate-state`
  # cuando el bucket S3 de estado esté creado en AWS Academy.
  # backend "s3" {
  #   use_lockfile = true
  #   encrypt      = true
  # }
}

provider "aws" {
  region = local.selected_region
}
