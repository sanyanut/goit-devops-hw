locals {
  is_postgres = contains(["postgres", "aurora-postgresql"], var.engine)

  # Aurora чи RDS визначає use_aurora, тому для перемикання змінювати engine не потрібно
  engine = var.use_aurora ? (
    local.is_postgres ? "aurora-postgresql" : "aurora-mysql"
    ) : (
    local.is_postgres ? "postgres" : "mysql"
  )

  default_engine_versions = {
    postgres            = "17"
    mysql               = "8.4"
    "aurora-postgresql" = "17.7" # LTS
    "aurora-mysql"      = "8.0"  # Aurora MySQL 3
  }

  engine_version = coalesce(var.engine_version, local.default_engine_versions[local.engine])
  instance_class = coalesce(var.instance_class, var.use_aurora ? "db.t4g.medium" : "db.t4g.micro")
  port           = coalesce(var.port, local.is_postgres ? 5432 : 3306)

  # Family: postgres17, aurora-postgresql17, mysql8.4, aurora-mysql8.0
  version_parts = split(".", local.engine_version)
  major_version = local.is_postgres ? local.version_parts[0] : join(".", slice(local.version_parts, 0, min(2, length(local.version_parts))))

  parameter_group_family = coalesce(var.parameter_group_family, "${local.engine}${local.major_version}")

  # Базові параметри. У MySQL немає log_statement і work_mem, тому використано найближчі аналоги
  default_parameters = local.is_postgres ? {
    max_connections = { value = "100", apply_method = "pending-reboot" }
    log_statement   = { value = "ddl", apply_method = "pending-reboot" }
    work_mem        = { value = "8192", apply_method = "pending-reboot" } # КБ
    } : {
    max_connections  = { value = "100", apply_method = "pending-reboot" }
    slow_query_log   = { value = "1", apply_method = "pending-reboot" }
    sort_buffer_size = { value = "524288", apply_method = "pending-reboot" } # байти
  }

  parameters = merge(local.default_parameters, var.parameters)

  # Пароль не задано — його створює RDS у Secrets Manager
  manage_password = nonsensitive(var.password == null)

  final_snapshot_identifier = var.skip_final_snapshot ? null : "${var.name}-final"

  tags = merge(var.tags, { Name = var.name })
}

# Підмережі, у яких може працювати БД
resource "aws_db_subnet_group" "main" {
  name        = "${var.name}-subnet-group"
  description = "Subnets for ${var.name}"
  subnet_ids  = var.subnet_ids

  tags = local.tags
}

############################################
# Security group: вхідний трафік лише на порт БД
############################################
resource "aws_security_group" "main" {
  name_prefix = "${var.name}-db-"
  description = "Database access for ${var.name}"
  vpc_id      = var.vpc_id

  tags = local.tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "cidr" {
  for_each = toset(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.main.id
  description       = "Database port from ${each.value}"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = local.port
  to_port           = local.port
}

# count, а не for_each: ID груп можуть бути невідомі до apply
resource "aws_vpc_security_group_ingress_rule" "security_group" {
  count = length(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.main.id
  description                  = "Database port from security group"
  referenced_security_group_id = var.allowed_security_group_ids[count.index]
  ip_protocol                  = "tcp"
  from_port                    = local.port
  to_port                      = local.port
}

############################################
# Parameter group інстансу: для RDS та інстансів Aurora.
# name_prefix + create_before_destroy потрібні, щоб змінювати family без конфлікту назв
############################################
resource "aws_db_parameter_group" "main" {
  name_prefix = "${var.name}-"
  description = "Instance parameters for ${var.name}"
  family      = local.parameter_group_family

  dynamic "parameter" {
    for_each = local.parameters

    content {
      name         = parameter.key
      value        = parameter.value.value
      apply_method = parameter.value.apply_method
    }
  }

  tags = local.tags

  lifecycle {
    create_before_destroy = true
  }
}
