# --- Тип бази даних ---

variable "name" {
  description = "Базова назва: ідентифікатор інстансу або кластера і префікс для пов'язаних ресурсів"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.name)) && length(var.name) <= 50
    error_message = "name: до 50 символів, малі латинські літери, цифри та одинарні дефіси, перша — літера."
  }
}

variable "use_aurora" {
  description = "true — Aurora Cluster із writer-інстансом, false — одна звичайна RDS instance"
  type        = bool
  default     = false
}

variable "engine" {
  description = "СУБД: postgres або mysql. Назви aurora-postgresql та aurora-mysql теж приймаються; Aurora чи RDS визначає лише use_aurora"
  type        = string
  default     = "postgres"

  validation {
    condition     = contains(["postgres", "mysql", "aurora-postgresql", "aurora-mysql"], var.engine)
    error_message = "engine: postgres, mysql, aurora-postgresql або aurora-mysql."
  }
}

variable "engine_version" {
  description = "Версія СУБД. null — версія за замовчуванням: postgres 17, mysql 8.4, aurora-postgresql 17.7, aurora-mysql 8.0"
  type        = string
  default     = null

  validation {
    condition     = var.engine_version == null || can(regex("^[0-9]+(\\.[0-9a-z_]+)*$", var.engine_version))
    error_message = "engine_version: наприклад 17, 17.7, 8.4 або 8.0.mysql_aurora.3.10.0."
  }
}

variable "parameter_group_family" {
  description = "Family для parameter group. null — визначається з engine та engine_version (наприклад postgres17)"
  type        = string
  default     = null
}

variable "instance_class" {
  description = "Клас інстансу. null — db.t4g.micro для RDS, db.t4g.medium для Aurora"
  type        = string
  default     = null

  validation {
    condition     = var.instance_class == null || can(regex("^db\\.", var.instance_class))
    error_message = "instance_class має починатися з db., наприклад db.t4g.medium."
  }
}

variable "multi_az" {
  description = "Висока доступність. RDS — резервна копія в іншій зоні; Aurora — щонайменше одна репліка-reader"
  type        = bool
  default     = false
}

variable "aurora_replica_count" {
  description = "Кількість реплік-reader в Aurora, крім writer (для звичайної RDS ігнорується)"
  type        = number
  default     = 0

  validation {
    condition     = var.aurora_replica_count >= 0 && var.aurora_replica_count <= 15
    error_message = "aurora_replica_count: від 0 до 15."
  }
}

# --- База даних і доступ ---

variable "db_name" {
  description = "Назва початкової бази даних"
  type        = string
  default     = "app"

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]{0,62}$", var.db_name))
    error_message = "db_name: латинські літери, цифри та _, перша — літера, до 63 символів."
  }
}

variable "username" {
  description = "Логін головного користувача (admin зарезервовано в PostgreSQL)"
  type        = string
  default     = "dbadmin"
}

variable "password" {
  description = "Пароль головного користувача. null — RDS генерує його і зберігає в AWS Secrets Manager (рекомендовано)"
  type        = string
  default     = null
  sensitive   = true
}

variable "port" {
  description = "Порт БД. null — 5432 для PostgreSQL, 3306 для MySQL"
  type        = number
  default     = null
}

# --- Мережа ---

variable "vpc_id" {
  description = "ID VPC, у якій створюється security group"
  type        = string
}

variable "subnet_ids" {
  description = "ID підмереж для DB Subnet Group: щонайменше дві в різних зонах доступності, бажано приватні"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "Потрібно щонайменше дві підмережі в різних зонах доступності."
  }
}

variable "allowed_cidr_blocks" {
  description = "CIDR-блоки, з яких дозволено підключення до БД"
  type        = list(string)
  default     = []
}

variable "allowed_security_group_ids" {
  description = "ID security groups, з яких дозволено підключення до БД"
  type        = list(string)
  default     = []
}

variable "publicly_accessible" {
  description = "Надати БД публічну IP-адресу"
  type        = bool
  default     = false
}

# --- Параметри СУБД ---

variable "parameters" {
  description = "Параметри СУБД, що доповнюють або замінюють базові (ключ — назва параметра)"
  type = map(object({
    value        = string
    apply_method = optional(string, "pending-reboot")
  }))
  default = {}
}

# --- Сховище ---

variable "allocated_storage" {
  description = "Початковий розмір диска, ГБ (лише RDS: сховище Aurora зростає автоматично)"
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Межа автоматичного збільшення диска, ГБ; 0 — вимкнено (лише RDS)"
  type        = number
  default     = 100
}

variable "storage_type" {
  description = "Тип диска (лише RDS)"
  type        = string
  default     = "gp3"
}

variable "storage_encrypted" {
  description = "Шифрувати сховище"
  type        = bool
  default     = true
}

variable "kms_key_id" {
  description = "ARN KMS-ключа для шифрування сховища. null — стандартний ключ aws/rds"
  type        = string
  default     = null
}

# --- Резервні копії та обслуговування ---

variable "backup_retention_period" {
  description = "Скільки днів зберігати автоматичні резервні копії (для Aurora — щонайменше 1)"
  type        = number
  default     = 7

  validation {
    condition     = var.backup_retention_period >= 0 && var.backup_retention_period <= 35
    error_message = "backup_retention_period: від 0 до 35."
  }
}

variable "deletion_protection" {
  description = "Заборонити видалення БД (перед terraform destroy потрібно вимкнути)"
  type        = bool
  default     = true
}

variable "skip_final_snapshot" {
  description = "Не створювати фінальний snapshot під час видалення БД"
  type        = bool
  default     = false
}

variable "apply_immediately" {
  description = "Застосовувати зміни одразу, а не у вікно обслуговування"
  type        = bool
  default     = false
}

variable "auto_minor_version_upgrade" {
  description = "Дозволити AWS самостійно оновлювати мінорну версію"
  type        = bool
  default     = false
}

variable "allow_major_version_upgrade" {
  description = "Дозволити оновлення мажорної версії під час зміни engine_version"
  type        = bool
  default     = false
}

variable "cloudwatch_logs_exports" {
  description = "Журнали для CloudWatch Logs: [\"postgresql\"] для PostgreSQL, [\"error\", \"slowquery\"] для MySQL"
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Додаткові теги для всіх ресурсів модуля"
  type        = map(string)
  default     = {}
}
