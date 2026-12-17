# Evaluación Final Transversal (EFT) – AUY1103 Infraestructura como Código I

## 1. Arquitectura de la Solución

La infraestructura despliega una arquitectura web de tres capas en AWS parametrizada para **cuatro ambientes** (**`dev`**, **`qa`**, **`staging`** y **`prod`**), con archivos dedicados (`dev.tfvars`, `qa.tfvars`, `staging.tfvars` y `prod.tfvars`):

- **Red (`terraform-aws-modules/vpc/aws`)**:
  - Módulo público del Terraform Registry (`version = "~> 6.0"`).
  - En **`dev`** y **`qa`**: **2 zonas de disponibilidad** (`cantidad_zonas = 2`) sin NAT Gateway (`enable_nat_gateway = false`).
  - En **`staging`**: **2 zonas de disponibilidad** (`cantidad_zonas = 2`) con **1 NAT Gateway** (`enable_nat_gateway = true`, `single_nat_gateway = true`).
  - En **`prod`**: **3 zonas de disponibilidad** (`cantidad_zonas = 3`) con **1 NAT Gateway** (`enable_nat_gateway = true`, `single_nat_gateway = true`).
  - En ambientes sin NAT Gateway (`!local.enable_nat_gateway && var.crear_subred_datos`), `aws_route.rds_public_access` agrega ruta hacia el Internet Gateway en la tabla de subredes privadas para permitir acceso desde DBeaver cuando la política del ambiente lo habilita.
- **Seguridad Modular (`modules/security-group`)**:
  - Módulo local reutilizable que centraliza `aws_security_group`, `aws_vpc_security_group_ingress_rule` (por CIDR y por Security Group) y `aws_vpc_security_group_egress_rule` para `sg_static`, `sg_backends` y `sg_rds`.
- **Balanceo de Carga (`modules/alb`)**:
  - Dos Application Load Balancers independientes: `alb_static` (Apache en `static_site`) y `alb_backend` (granja Docker `nginx:alpine` en `backends`).
- **Cómputo (`modules/ec2-web`)**:
  - Instancias EC2 Ubuntu 24.04 con IMDSv2 obligatorio (`http_tokens = "required"`), volumen raíz `gp3` cifrado y validaciones `precondition`/`postcondition`.
- **Base de Datos (`aws_db_instance.main`)**:
  - Instancia RDS MySQL 8.0 con almacenamiento, clase de instancia, Multi-AZ, retención de backups, `deletion_protection` y `skip_final_snapshot` parametrizados por ambiente.
- **Nuevos Objetos Incorporados (Ítem I)**:
  - **Bucket S3 de Assets (`aws_s3_bucket.app_assets`)**: con `random_id.bucket_suffix`, versionado (`aws_s3_bucket_versioning`), cifrado AES256 (`aws_s3_bucket_server_side_encryption_configuration`) y bloqueo total de acceso público (`aws_s3_bucket_public_access_block`).
  - **AWS SSM Parameter Store (`aws_ssm_parameter.app_config`)**: creado con `for_each` para almacenar parámetros de configuración del despliegue (`/${local.base_name}/<clave>`).
  - **CloudWatch Audit Log Group (`aws_cloudwatch_log_group.audit`)**: habilitado mediante `count` en `staging` y `prod`.

---

## 2. Optimizaciones Implementadas (Ítem II)

1. **Cuatro ambientes de despliegue (`dev`, `qa`, `staging`, `prod`)**:
   - Validación en `var.environment` (`variables.tf`), configuración completa en `local.config_by_environment` (`locals.tf`) y archivos `dev.tfvars`, `qa.tfvars`, `staging.tfvars`, `prod.tfvars`.
2. **Parametrización de tamaños de instancia**:
   - **EC2**: `var.instance_types_by_environment` (`dev`/`qa` = `t3.micro`, `staging`/`prod` = `t3.small`) con override opcional mediante `var.instance_type`.
   - **RDS**: `var.db_instance_classes_by_environment` (`dev`/`qa`/`staging` = `db.t3.micro`, `prod` = `db.t3.small`) con override opcional mediante `var.db_instance_class`.
3. **Parametrización de regiones**:
   - `var.region_by_environment` y `var.region` opcional conectados al proveedor mediante `local.selected_region` en `terraform.tf` (`provider "aws" { region = local.selected_region }`).
4. **Parametrización de políticas de seguridad**:
   - `var.security_policies_by_environment` controla por ambiente: `allow_ssh_admin`, `allow_rds_from_workstation`, `rds_publicly_accessible` y `alb_allowed_cidrs`.
   - Refactorización de todos los Security Groups de EC2 y RDS al módulo local `modules/security-group`.

---

## 3. Matriz de Parámetros por Ambiente (`dev`, `qa`, `staging`, `prod`)

| Parámetro / Recurso | `dev` | `qa` | `staging` | `prod` |
| :--- | :---: | :---: | :---: | :---: |
| **VPC CIDR (`.tfvars`)** | `10.0.0.0/16` | `10.20.0.0/16` | `10.30.0.0/16` | `10.10.0.0/16` |
| **Región por defecto** | `us-east-1` | `us-east-1` | `us-east-1` | `us-east-1` |
| **Backends Docker** | `2` | `3` | `3` | `4` |
| **Tipo de instancia EC2** | `t3.micro` | `t3.micro` | `t3.small` | `t3.small` |
| **Clase de instancia RDS** | `db.t3.micro` | `db.t3.micro` | `db.t3.micro` | `db.t3.small` |
| **Zonas de disponibilidad** | `2` | `2` | `2` | `3` |
| **NAT Gateway** | No | No | Sí (`1`) | Sí (`1`) |
| **RDS Almacenamiento (GiB)** | `20` | `20` | `25` | `30` |
| **RDS Multi-AZ** | No | No | No | Sí |
| **Retención backups RDS (días)** | `1` | `3` | `5` | `7` |
| **Snapshot final RDS** | Según `var.conservar_datos` | Sí | Sí | Sí |
| **`deletion_protection` RDS** | `false` | `false` | `false` | `true` |
| **SSH Admin (puerto 22)** | Sí | Sí | No | No |
| **RDS accesible desde workstation** | Sí | Sí | No | No |
| **CloudWatch Audit Logs (`count`)** | No (`0`) | No (`0`) | Sí (`1`) | Sí (`1`) |
| **S3 `force_destroy`** | `true` | `true` | `true` | `false` |

---

## 4. Backend Remoto S3 y Control de Estado (IE 2.3.1 / IE 2.3.2)

- En `terraform.tf` se incluye el bloque `backend "s3"` comentado (con `use_lockfile = true` y `encrypt = true`) y en `backend.hcl.example` un ejemplo de configuración.
- Para migrar el estado local a S3 una vez creado el bucket de estado en AWS:
  1. Copiar `backend.hcl.example` a `backend.hcl` y ajustar `bucket`, `key` y `region`.
  2. Descomentar el bloque `backend "s3"` en `terraform.tf`.
  3. Ejecutar:
     ```powershell
     terraform init -backend-config="backend.hcl" -migrate-state
     ```
- Para detectar y corregir discrepancias entre el estado y la infraestructura real:
  ```powershell
  terraform plan -refresh-only -var-file="dev.tfvars"
  terraform state list
  ```

---

## 5. Módulos y Funciones Internas de Terraform (IL 4.1 / IE 5.2)

### Módulos
- **Registro público**: `terraform-aws-modules/vpc/aws` (`~> 6.0`).
- **Módulos locales**:
  - `modules/ec2-web`: instancias EC2 Ubuntu 24.04 con IMDSv2, volumen `gp3` cifrado y `precondition`/`postcondition`.
  - `modules/alb`: Application Load Balancer, Security Group, Target Group, Listener HTTP y Target Group Attachments.
  - `modules/security-group`: módulo reutilizable para Security Groups y reglas `aws_vpc_security_group_ingress_rule` / `aws_vpc_security_group_egress_rule`.

### Funciones internas principales
| Categoría | Funciones | Uso en el proyecto |
| :--- | :--- | :--- |
| **Cadenas** | `lower()`, `upper()`, `title()`, `format()`, `replace()`, `trimspace()`, `substr()`, `join()` | Prefijo `local.base_name`, etiquetas `common_tags`, nombres ALB/TG <= 32 caracteres y `user_data`. |
| **Colecciones** | `lookup()`, `coalesce()`, `merge()`, `slice()`, `contains()`, `length()`, `keys()`, `values()`, `zipmap()`, `concat()`, `flatten()`, `distinct()`, `try()` | Selección de configuración, región, instancia y políticas de seguridad por ambiente; mapeo de subredes y AZs. |
| **Red** | `cidrsubnet()`, `cidrnetmask()`, `cidrhost()` | Cálculo dinámico de subredes públicas/privadas, máscara de VPC y gateways. |
| **Codificación y validación** | `templatefile()`, `fileexists()`, `jsonencode()`, `can()`, `regex()`, `alltrue()`, `tonumber()`, `tostring()` | Plantilla `user_data`, JSON de resumen y validaciones estrictas en `variables.tf`. |

---

## 6. Guía de Ejecución y Verificación (Ítem I e Ítem II)

```powershell
# 1. Verificar credenciales activas de AWS Academy
aws sts get-caller-identity

# 2. Inicializar, formatear y validar
terraform init
terraform fmt -check -recursive
terraform validate

# 3. Desplegar en dev
terraform plan -var-file="dev.tfvars" -out="dev.tfplan"
terraform apply "dev.tfplan"

# 4. Verificar recursos desplegados y outputs
terraform output
aws ec2 describe-instances --filters "Name=tag:Environment,Values=DEV" --query "Reservations[].Instances[].{ID:InstanceId,Type:InstanceType,State:State.Name}" --output table
aws elbv2 describe-load-balancers --query "LoadBalancers[].{Name:LoadBalancerName,DNS:DNSName,State:State.Code}" --output table
aws rds describe-db-instances --query "DBInstances[].{ID:DBInstanceIdentifier,Class:DBInstanceClass,Status:DBInstanceStatus}" --output table
aws s3 ls
aws ssm get-parameters-by-path --path "/empresa-proyecto-dev" --output table

# 5. Validar planes de qa, staging y prod (y override por CLI)
terraform plan -var-file="qa.tfvars"
terraform plan -var-file="staging.tfvars"
terraform plan -var-file="prod.tfvars"
terraform plan -var-file="staging.tfvars" -var="region=us-west-2" -var="instance_type=t3.medium"

# 6. Depuración (opcional)
$env:TF_LOG="INFO"
terraform console -var-file="dev.tfvars"

# 7. Limpiar recursos al finalizar
terraform destroy -var-file="dev.tfvars" -auto-approve
```

---

## 7. Lista de Evidencias / Capturas Recomendadas para la Entrega

1. **Consola AWS Academy y credenciales**: `aws sts get-caller-identity` mostrando cuenta activa.
2. **Validación y Plan (`dev`)**: `terraform fmt -check -recursive`, `terraform validate` y `terraform plan -var-file="dev.tfvars"`.
3. **Despliegue (`apply`) y Outputs**: `terraform apply` exitoso y `terraform output` completo (DNS de ALBs, `assets_bucket_name`, `ssm_parameter_names`, `security_policy_summary`).
4. **Verificación en Consola AWS / CLI**:
   - Instancias EC2 (`static-site` y `backends`), Load Balancers (`alb_static`, `alb_backend`), y página web cargando desde el DNS del ALB.
   - Instancia RDS MySQL disponible.
   - **Nuevos objetos**: Bucket S3 (`app_assets` con versionado/cifrado/bloqueo público) y parámetros en AWS SSM Parameter Store.
5. **Optimizaciones Ítem II**:
   - `terraform plan` comparando `qa.tfvars`, `staging.tfvars` y `prod.tfvars` (mostrando los 4 ambientes, cambio de `t3.micro` a `t3.small`, `db.t3.small` en `prod`, y reglas de seguridad diferenciadas).
   - Prueba de override por CLI (`-var="region=..."` / `-var="instance_type=..."`).
6. **Ciclo de vida y limpieza**: `terraform destroy -var-file="dev.tfvars"` completado sin errores.
