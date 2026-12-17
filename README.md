# Evaluación Parcial 2 Terraform - AUY1103

## 1. Arquitectura de la Solución

La infraestructura despliega una arquitectura web de tres capas en AWS parametrizada para tres ambientes (**`dev`**, **`qa`** y **`prod`**), donde los archivos `.tfvars` definen únicamente los parámetros de ambiente y red (`environment`, `vpc_cidr`, `cantidad_zonas`, `crear_subred_datos`):

- **Red (Módulo de Registro `terraform-aws-modules/vpc/aws`)**:
  - En **`dev`** y **`qa`** utiliza **2 zonas de disponibilidad** (`cantidad_zonas = 2`, con 2 subredes públicas y 2 subredes de datos cuando `crear_subred_datos = true`) sin NAT Gateway (`enable_nat_gateway = false`).
  - En **`prod`** escala a **3 zonas de disponibilidad** (`cantidad_zonas = 3`, con 3 subredes públicas y 3 subredes de datos) y habilita **un único NAT Gateway** (`enable_nat_gateway = local.is_prod` y `single_nat_gateway = true`).
  - Para permitir la conexión directa desde **DBeaver** (PC del estudiante) a RDS en **`dev`** sin NAT Gateway, el recurso condicional `aws_route.rds_public_access` (`count = !local.is_prod && var.crear_subred_datos ? 1 : 0`) asocia la salida al Internet Gateway en la tabla de ruteo de datos fuera de producción.
- **Balanceo de Carga (`modules/alb`)**:
  - Dos Application Load Balancers independientes: `alb_static` (para el sitio web estático con Apache) y `alb_backend` (para la granja de servidores Docker con `nginx:alpine`).
- **Cómputo (`modules/ec2-web`)**:
  - Un servidor de sitio estático (`module.static_site`) y múltiples servidores backend Docker (`module.backends` con `for_each`), escalando en cantidad (**2 en `dev`**, **3 en `qa`**, **4 en `prod`**) y en tipo de instancia (**`t3.micro`** por defecto en `dev`/`qa`, **`t3.small`** en `prod`).
- **Base de Datos (`aws_db_instance.main`)**:
  - Instancia RDS MySQL 8.0 con parámetros diferenciados por ambiente desde `local.config_by_environment` (almacenamiento de **20 GiB** en `dev`/`qa` y **30 GiB** en `prod`, Multi-AZ, retención de backups, protección contra borrado y snapshot final).
- **Exclusión de CDN**: Por las restricciones del AWS Academy Learner Lab, la CDN (S3 + CloudFront) queda fuera de esta evaluación. Solo **`dev`** se aplica con `terraform apply`; **`qa`** y **`prod`** se demuestran con `terraform plan`.

---

## 2. Convención de Nombres y Etiquetas (IE 5.1.1)

- **Prefijo estándar (`local.base_name`)**: Se construye en `locals.tf` combinando `lower()`, `trimspace()`, `format()`, `replace()` y `substr()` para garantizar el formato `empresa-proyecto-<ambiente>` (`empresa-proyecto-dev`, `empresa-proyecto-qa`, `empresa-proyecto-prod`).
- **Límite de 32 caracteres en ALB y Target Group**: En `modules/alb/main.tf` se aplica `substr(format("%s-alb", local.normalized_name), 0, 32)` y `trimsuffix(..., "-")` para cumplir el máximo estricto de 32 caracteres de AWS ELBv2.
- **Etiquetas comunes (`local.common_tags`)**:
  - `Environment`: Generada en mayúsculas con `upper()` (`DEV`, `QA`, `PROD`).
  - `Owner`: Integrantes formateados con `title()`, `lower()`, `trimspace()`, `distinct()` y unidos mediante `join(" - ", ...)` (`Ian Rojas - Felipe Santibanez`, usando `-` dado que AWS RDS y ELBv2 no admiten comas en valores de etiquetas).
- **Contenido Web (`user_data.sh.tftpl`)**: Renderizado con `templatefile()`, `fileexists()` y `jsonencode()`, mostrando en el HTML el ambiente en mayúsculas (`DEV` / `QA` / `PROD`), los integrantes con `title()`, el tipo de instancia y las zonas de disponibilidad unidas con `join()`.

---

## 3. Matriz de Condiciones y Parámetros por Ambiente (IE 5.2.1, IE 5.2.2)

| Parámetro / Recurso | `dev` | `qa` | `prod` | Técnica Exigida e Implementada | Ubicación |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Backends Docker** | `2` | `3` | `4` | Mapa `local.config_by_environment` + `lookup(local.environment_config, "backend_count", 2)` | `locals.tf`, `main.tf` |
| **Tipo de instancia** | `t3.micro` | `t3.micro` | `t3.small` | `lookup(local.instance_types_by_environment, local.normalized_environment, "t3.micro")` con valor por defecto | `locals.tf` |
| **Zonas de disponibilidad** | `2` | `2` | `3` | `var.cantidad_zonas` + `slice(data.aws_availability_zones.available.names, 0, local.az_count)` y subredes con `cidrsubnet()` | `variables.tf`, `locals.tf` |
| **Subredes de datos** | Según `var.crear_subred_datos` | Según `var.crear_subred_datos` | Según `var.crear_subred_datos` | Condicional `var.crear_subred_datos ? [for index in range(local.az_count) : cidrsubnet(...)] : []` | `variables.tf`, `locals.tf` |
| **NAT Gateway** | No | No | Sí (1 solo) | Condición sobre `local.is_prod` (`enable_nat_gateway = local.is_prod`, `single_nat_gateway = true`) | `locals.tf`, `main.tf` |
| **RDS Almacenamiento (GiB)** | `20` | `20` | `30` | `lookup(local.environment_config, "allocated_storage", 20)` en `local.config_by_environment` | `locals.tf`, `main.tf` |
| **RDS Multi-AZ** | No | No | Sí | Operador ternario `local.is_prod ? true : false` | `main.tf` |
| **Retención de backups RDS (días)** | `1` | `3` | `7` | `lookup(local.environment_config, "backup_retention", 1)` | `locals.tf`, `main.tf` |
| **Snapshot final de RDS** | Según `var.conservar_datos` | Sí | Sí | Condición compuesta (`\|\|`, `!`): `skip_final_snapshot = !(local.is_prod \|\| local.normalized_environment == "qa" \|\| var.conservar_datos)` | `locals.tf`, `main.tf` |
| **`deletion_protection` de RDS** | `false` | `false` | `true` | Operador ternario `local.is_prod ? true : false` | `main.tf` |
| **Regla de administración (puerto 22)** | Sí | No | No | `dynamic "ingress"` con `for rule_name, rule in local.ec2_security_rules : rule_name => rule if contains(rule.environments, var.environment)` | `locals.tf`, `main.tf` |
| **Log Group de Auditoría (`count`)** | No (`0`) | No (`0`) | Sí (`1`) | Recurso condicional `count = local.is_prod ? 1 : 0` en `aws_cloudwatch_log_group.prod_audit` | `main.tf` |
| **Etiqueta `Environment`** | `DEV` | `QA` | `PROD` | `upper(local.normalized_environment)` | `locals.tf` |
| **Prefijo de nombres** | `empresa-proyecto-dev` | `empresa-proyecto-qa` | `empresa-proyecto-prod` | `lower()`, `format()`, `replace()`, `substr()` (máx. 32 caracteres en ALB y TG) | `locals.tf`, `modules/alb/main.tf` |

---

## 4. Tabla de Funciones Built-in Utilizadas (IE 5.1.1, IE 5.1.2)

| Categoría | Función | Archivo | Uso específico en el proyecto |
| :--- | :--- | :--- | :--- |
| **Cadenas** *(8 usadas, mín. 5)* | `lower()` | `locals.tf`, `variables.tf`, `modules/alb/main.tf` | Normalización a minúsculas de `environment`, `empresa`, `proyecto` y nombres de ALB/TG. |
| **Cadenas** | `upper()` | `locals.tf` | Etiqueta `Environment` (`DEV`, `QA`, `PROD`), código de asignatura y título en `user_data`. |
| **Cadenas** | `title()` | `locals.tf` | Capitalización de los nombres de los integrantes del equipo (`Ian Rojas, Felipe Santibanez`). |
| **Cadenas** | `format()` | `locals.tf`, `main.tf`, `outputs.tf`, `modules/alb/main.tf` | Construcción del prefijo `empresa-proyecto-env`, nombres de SG, RDS, ALB, TG y comandos SSH. |
| **Cadenas** | `replace()` | `locals.tf`, `modules/alb/main.tf` | Sanitización de caracteres no alfanuméricos por guiones (`-`). |
| **Cadenas** | `trimspace()` | `locals.tf`, `variables.tf` | Limpieza de espacios y saltos de línea en la IP pública detectada y variables de entrada. |
| **Cadenas** | `substr()` | `locals.tf`, `modules/alb/main.tf` | Recorte del prefijo base y límite máximo de 32 caracteres para ALB y Target Group. |
| **Cadenas** | `join()` | `locals.tf`, `main.tf` | Unión de la lista de integrantes formateados y de las zonas de disponibilidad para `user_data`. |
| **Colecciones** *(13 usadas, mín. 5)* | `lookup()` | `locals.tf`, `main.tf` | Obtención de `backend_count`, `az_count`, `backup_retention`, `allocated_storage` e `instance_type` con valor por defecto `"t3.micro"`. |
| **Colecciones** | `merge()` | `locals.tf`, `main.tf`, `modules/ec2-web/main.tf` | Fusión de `common_tags` con etiquetas por componente y fusión de reglas de seguridad EC2. |
| **Colecciones** | `slice()` | `locals.tf` | Selección de 2 zonas en `dev`/`qa` y 3 zonas en `prod` desde `data.aws_availability_zones`. |
| **Colecciones** | `contains()` | `variables.tf`, `main.tf`, `outputs.tf` | Validación de `var.environment` y filtro `if contains(rule.environments, var.environment)` en `dynamic "ingress"`. |
| **Colecciones** | `length()` | `variables.tf`, `locals.tf`, `main.tf`, `modules/alb/variables.tf` | Validación de mínimo de subredes y conteo de AZs. |
| **Colecciones** | `keys()` | `locals.tf` | Obtención de las claves de ambientes disponibles en `local.config_by_environment`. |
| **Colecciones** | `values()` | `outputs.tf` | Extracción de la lista de atributos de instancias del mapa `module.backends`. |
| **Colecciones** | `zipmap()` | `locals.tf`, `outputs.tf` | Mapeo directo entre cada zona de disponibilidad seleccionada y su subred pública. |
| **Colecciones** | `concat()` | `locals.tf` | Concatenación de listas de subredes públicas y privadas. |
| **Colecciones** | `flatten()` | `locals.tf` | Aplanamiento de listas anidadas de subredes de la VPC. |
| **Colecciones** | `distinct()` | `locals.tf` | Eliminación de duplicados en la lista de integrantes del equipo. |
| **Colecciones** | `coalesce()` | `locals.tf` | Selección del primer valor no nulo entre variables opcionales y el resultado de `lookup()`. |
| **Colecciones** | `try()` | `locals.tf` | Obtención resiliente de la IP pública del estudiante desde `data.http.public_ip`. |
| **Red** *(3 usadas, mín. 2)* | `cidrsubnet()` | `locals.tf` | Cálculo dinámico de subredes públicas (`/24`) y privadas (`/24`) a partir de `var.vpc_cidr`. |
| **Red** | `cidrnetmask()` | `variables.tf`, `locals.tf`, `outputs.tf` | Validación sintáctica del CIDR de la VPC y exposición de la máscara de red (`255.255.0.0`). |
| **Red** | `cidrhost()` | `locals.tf`, `outputs.tf` | Cálculo de la dirección IP del gateway (primer host) de cada subred pública. |
| **Codificación y archivos** *(3 usadas, mín. 1)* | `templatefile()` | `main.tf` | Renderizado de la plantilla `user_data` parametrizada por rol y ambiente. |
| **Codificación y archivos** | `fileexists()` | `locals.tf` | Verificación del nombre de archivo de plantilla (`user_data.sh.tftpl` o `user_data_sh.tftpl`). |
| **Codificación y archivos** | `jsonencode()` | `main.tf`, `outputs.tf` | Generación de `/etc/app-metadata/info.json` en las instancias EC2 y output `environment_parameters_summary`. |
| **Tipos y validación** *(4 usadas, mín. 1)* | `can()` | `variables.tf`, `modules/ec2-web/main.tf` | Evaluación booleana de expresiones `regex()` y `cidrnetmask()` en bloques `validation` y `precondition`. |
| **Tipos y validación** | `regex()` | `variables.tf`, `modules/ec2-web/main.tf` | Validación de formato de región AWS, `empresa`, `proyecto`, `db_username` e ID de AMI (`^ami-[0-9a-f]+$`). |
| **Tipos y validación** | `tonumber()` | `variables.tf` | Conversión y validación numérica del prefijo CIDR (`<= 20`) y almacenamiento de RDS. |
| **Tipos y validación** | `tostring()` | `variables.tf`, `datos.tf`, `main.tf` | Conversión de índices numéricos de backends (`"1"`, `"2"`, ...) para claves de `for_each`. |

---

## 5. Validaciones, Precondiciones, Postcondiciones y `prevent_destroy` (IE 5.3.1, IE 5.3.2)

- **Bloques `validation`**: Implementados en `variables.tf` (`region`, `vpc_cidr`, `cantidad_zonas`, `empresa`, `proyecto`, `environment`, `backend_count`, `db_username`, `db_allocated_storage`) y en `modules/alb/variables.tf` (`subnet_ids` con al menos 2 zonas).
- **Bloques `precondition` y `postcondition`**:
  - En `aws_db_instance.main` (`main.tf`):
    - `precondition`: Verifica que el tipo de instancia EC2 esté disponible en las zonas seleccionadas (`local.instance_type_available_in_azs`) y que existan al menos 2 subredes disponibles para el grupo de subredes de RDS.
    - `postcondition`: Verifica después del despliegue que la instancia RDS escuche en el puerto `3306` y tenga al menos `20 GiB` asignados (`self.port == 3306 && self.allocated_storage >= 20`).
  - En `aws_instance.this` (`modules/ec2-web/main.tf`):
    - `precondition`: Valida que `var.ami` cumpla el patrón `^ami-[0-9a-f]+$` y que tenga al menos un Security Group.
    - `postcondition`: Comprueba que la instancia haya recibido una IP privada (`self.private_ip != ""`).
- **Explicación de `prevent_destroy` vs `deletion_protection` (IE 5.3.2)**:
  - En Terraform, el meta-argumento `lifecycle { prevent_destroy = true }` **solo acepta valores booleanos literales** (`true` o `false`) y **no permite expresiones condicionales ni variables** (como `prevent_destroy = local.is_prod`).
  - Si se dejara `prevent_destroy = true` activo en el código compartido por los tres ambientes, bloquearía la ejecución de `terraform destroy -var-file=dev.tfvars` al finalizar el laboratorio en `dev`.
  - Por ello, la protección condicional contra borrado entre ambientes se implementa mediante el atributo del recurso `deletion_protection = local.is_prod ? true : false` (que evalúa a `false` en `dev`/`qa` y a `true` en `prod`), dejando `prevent_destroy` documentado en el bloque `lifecycle` de `main.tf`.

---

## 6. Documentación de Módulos y Meta-argumentos de Iteración (IE 5.5.1, IE 5.5.2)

### Módulo Público del Registro (`terraform-aws-modules/vpc/aws`)
Recibe valores calculados dinámicamente desde `locals.tf`: `name = local.base_name`, `azs = local.azs`, `public_subnets = local.public_subnets`, `private_subnets = local.private_subnets`, `enable_nat_gateway = local.is_prod` y `single_nat_gateway = true`.

### Módulos Locales
1. **`modules/ec2-web`**:
   - **Propósito**: Aprovisionar instancias EC2 Ubuntu 24.04 con IMDSv2 obligatorio, volumen raíz `gp3` cifrado y validaciones `precondition`/`postcondition`.
   - **Variables de entrada**: `name`, `ami`, `key_name`, `instance_type`, `subnet_id`, `security_group_ids`, `user_data`, `iam_instance_profile`, `tags`.
   - **Outputs**: `id`, `availability_zone`, `private_ip`, `public_ip`.
2. **`modules/alb`**:
   - **Propósito**: Crear un Application Load Balancer externo, su Security Group, Target Group, Listener HTTP (puerto 80) y adjuntar dinámicamente las instancias destino, asegurando nombres de hasta 32 caracteres.
   - **Variables de entrada**: `name`, `vpc_id`, `subnet_ids`, `allowed_cidr`, `ingress_rules`, `target_port`, `health_check_path`, `targets`, `tags`.
   - **Outputs**: `dns_name`, `arn`, `security_group_id`, `target_group_arn`, `arn_suffix`.

### Uso de `count`, `for_each` y `for ... if` (IE 5.5.2)
- **`count`**: Utilizado en `aws_cloudwatch_log_group.prod_audit` (`count = local.is_prod ? 1 : 0`) y en `aws_route.rds_public_access` (`count = !local.is_prod && var.crear_subred_datos ? 1 : 0`).
- **`for_each`**: Utilizado en `module "backends"` (`for_each = toset(...)`), en `aws_vpc_security_group_ingress_rule.servers_from_alb` y en `aws_lb_target_group_attachment.this` para mantener identidades estables por clave sin renumeraciones al escalar de 2 a 3 o 4 instancias.
- **Expresiones `for` con filtro (`if`)**: Utilizadas en el bloque `dynamic "ingress"` de los Security Groups EC2 (`for rule_name, rule in local.ec2_security_rules : rule_name => rule if contains(rule.environments, var.environment)`) y en el output `active_admin_rules`.

---

## 7. Comparación de Planes (`dev`, `qa`, `prod`) y Análisis del Cambio de VPC (IE 5.6.1)

### Comandos de Ejecución y Comparación
```bash
terraform init
terraform fmt -check -recursive
terraform validate

# Despliegue real en dev (Learner Lab)
terraform plan -var-file=dev.tfvars -out=dev.tfplan
terraform apply dev.tfplan

# Demostración mediante plan en qa y prod (contra el estado actual o en limpio)
terraform plan -var-file=qa.tfvars > plan-qa.txt
terraform plan -var-file=prod.tfvars > plan-prod.txt
```

### Análisis Técnico del Cambio de VPC al ejecutar `plan` de `qa` o `prod` sobre el estado de `dev`
Cuando el estado (`terraform.tfstate`) contiene la infraestructura desplegada de `dev` (`vpc_cidr = "10.0.0.0/16"`) y se ejecuta `terraform plan -var-file=qa.tfvars` (`vpc_cidr = "10.20.0.0/16"`) o `terraform plan -var-file=prod.tfvars` (`vpc_cidr = "10.10.0.0/16"`):

1. **Reemplazo forzado (`-/+`) del bloque CIDR de la VPC**: En AWS EC2, el atributo `cidr_block` del recurso `aws_vpc` es inmutable. Cambiar de `10.0.0.0/16` a `10.20.0.0/16` o `10.10.0.0/16` fuerza la destrucción y recreación (`# module.vpc.aws_vpc.this[0] must be replaced`) de la VPC completa.
2. **Efecto cascada en subredes y componentes dependientes**:
   - Todas las subredes calculadas con `cidrsubnet(var.vpc_cidr, 8, ...)` cambian su bloque CIDR y su `vpc_id`, forzando el reemplazo de las subredes públicas y privadas.
   - En **`prod`**, además de cambiar los CIDR, `var.cantidad_zonas` (`local.az_count`) pasa de `2` a `3`, por lo que `slice()` agrega una **tercera zona de disponibilidad (`us-east-1c`)**, creando una 3.ª subred pública (`10.10.2.0/24`), una 3.ª subred privada (`10.10.12.0/24`) y aprovisionando **1 EIP + 1 NAT Gateway** (`enable_nat_gateway = true`, `single_nat_gateway = true`).
   - Los Security Groups, ALB, Target Groups, instancias EC2 (`t3.micro` -> `t3.small` en `prod`, más los backends `"3"` y `"4"`) y el grupo de subredes de RDS dependen del `vpc_id` y de los `subnet_ids`, por lo que también se marcan para reemplazo o actualización.
3. **Diferencias clave en RDS y Seguridad en el plan**:
   - En `qa`: `backup_retention_period` cambia de `1` a `3`, `skip_final_snapshot` pasa a `false` (define `final_snapshot_identifier = "empresa-proyecto-qa-rds-final"`), los backends suben a `3` y desaparece la regla `ingress` del puerto `22` en los Security Groups EC2.
   - En `prod`: `allocated_storage` sube de `20` a `30` (desde `local.config_by_environment`), `multi_az` pasa a `true`, `backup_retention_period` sube a `7`, `deletion_protection` pasa a `true`, `skip_final_snapshot` es `false`, los backends suben a `4` con `t3.small` y se agrega `aws_cloudwatch_log_group.prod_audit[0]`.

---

## 8. Ciclo de Persistencia de Datos en RDS (`dev`) (IE 5.4.2)

1. **Verificación e inserción del dato inicial en `dev` (DBeaver o cliente MySQL)**:
   ```bash
   RDS_HOST=$(terraform output -raw rds_endpoint | cut -d: -f1)
   RDS_PASS=$(terraform output -raw rds_password)
   mysql -h "$RDS_HOST" -u adminuser -p"$RDS_PASS" appdb -e "
     CREATE TABLE IF NOT EXISTS evidencias (id INT AUTO_INCREMENT PRIMARY KEY, integrante VARCHAR(100), fecha TIMESTAMP DEFAULT CURRENT_TIMESTAMP);
     INSERT INTO evidencias (integrante) VALUES ('Ian Rojas y Felipe Santibanez - Persistente');
     SELECT * FROM evidencias;
   "
   ```
2. **Destrucción generando Snapshot Final (`conservar_datos = true`)**:
   ```bash
   terraform destroy -var-file=dev.tfvars -var="conservar_datos=true"
   ```
   Al pasar `conservar_datos = true`, la expresión `!(local.is_prod || local.normalized_environment == "qa" || var.conservar_datos)` evalúa a `false` (`skip_final_snapshot = false`) y AWS RDS guarda el snapshot `empresa-proyecto-dev-rds-final` antes de eliminar la instancia.
3. **Restauración desde el Snapshot Final (`snapshot_restauracion`)**:
   ```bash
   terraform apply -var-file=dev.tfvars -var="snapshot_restauracion=empresa-proyecto-dev-rds-final"
   ```
4. **Verificación del dato restaurado**:
   ```bash
   RDS_HOST=$(terraform output -raw rds_endpoint | cut -d: -f1)
   RDS_PASS=$(terraform output -raw rds_password)
   mysql -h "$RDS_HOST" -u adminuser -p"$RDS_PASS" appdb -e "SELECT * FROM evidencias;"
   ```
5. **Cierre definitivo del laboratorio sin snapshot (`conservar_datos = false`)**:
   ```bash
   terraform destroy -var-file=dev.tfvars -var="conservar_datos=false"
   aws rds delete-db-snapshot --db-snapshot-identifier empresa-proyecto-dev-rds-final
   ```

---

## 9. Sesión de `terraform console` y Bitácora de Depuración (IE 5.6.2)

### Comandos para demostrar en `terraform console`
Ejecutar `terraform console -var-file=dev.tfvars` (y repetir con `-var-file=prod.tfvars`) y probar las siguientes expresiones:

```hcl
# 1. Funciones de cadenas (prefijo, Environment en mayúsculas e integrantes con title() y join())
local.base_name
local.common_tags["Environment"]
local.formatted_team_members

# 2. Mapa de configuración y lookup() con valor por defecto
local.environment_config
lookup(local.instance_types_by_environment, local.normalized_environment, "t3.micro")
local.backend_count
local.rds_backup_retention
local.rds_allocated_storage

# 3. Funciones de red y colecciones (slice, cidrsubnet, cidrhost, cidrnetmask, zipmap)
local.azs
local.public_subnets
local.private_subnets
local.az_public_subnet_map
local.public_subnet_gateways
local.vpc_netmask

# 4. Condición compuesta (||, !) de skip_final_snapshot y filtro for ... if de reglas SSH
local.rds_skip_final_snapshot
[for k, r in local.ec2_security_rules : k if contains(r.environments, var.environment)]
```

### Incidencias Documentadas para la Bitácora
1. **Incidencia 1 (Funciones de Cadena y Longitud de ALB)**:
   - *Síntoma*: Error de validación en AWS ELBv2 cuando el nombre del ALB o Target Group supera los 32 caracteres o termina en guion (`-`) tras aplicar `substr()`.
   - *Diagnóstico*: Prueba interactiva en `terraform console` evaluando `length(substr(format("%s-alb", ...), 0, 32))`.
   - *Corrección*: Combinación de `lower()`, `replace()`, `substr(..., 0, 32)` y `trimsuffix(..., "-")` en `modules/alb/main.tf`.
2. **Incidencia 2 (Condición Compuesta `skip_final_snapshot` en RDS)**:
   - *Síntoma*: AWS RDS rechaza `skip_final_snapshot = false` en `qa`, `prod` o `dev` (con `conservar_datos = true`) si `final_snapshot_identifier` es `null`.
   - *Diagnóstico*: `terraform plan -var-file=qa.tfvars`.
   - *Corrección*: Cálculo coordinado de `skip_final_snapshot = !(local.is_prod || local.normalized_environment == "qa" || var.conservar_datos)` junto con `final_snapshot_identifier = !(...) ? null : format("%s-rds-final", local.base_name)` en `main.tf`.
3. **Incidencia 3 (Conexión desde DBeaver a RDS en `dev` sin NAT Gateway)**:
   - *Síntoma*: Timeout al intentar conectar desde DBeaver a la instancia RDS en `dev` porque las subredes de datos no tenían salida hacia el Internet Gateway.
   - *Diagnóstico*: Inspección de la tabla de ruteo de las subredes de datos en `dev`.
   - *Corrección*: Inclusión del recurso condicional `aws_route.rds_public_access` (`count = !local.is_prod && var.crear_subred_datos ? 1 : 0`) hacia `module.vpc.igw_id` para habilitar el retorno de tráfico hacia DBeaver en `dev` manteniendo el aislamiento por Security Group (`${local.student_ip}/32`).
