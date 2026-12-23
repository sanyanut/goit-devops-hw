locals {
  # multi_az = true гарантує щонайменше одну репліку, на яку Aurora перемкнеться в разі збою
  aurora_replica_count  = max(var.aurora_replica_count, var.multi_az ? 1 : 0)
  aurora_instance_count = var.use_aurora ? 1 + local.aurora_replica_count : 0
}

# Parameter group кластера (use_aurora = true)
resource "aws_rds_cluster_parameter_group" "main" {
  count = var.use_aurora ? 1 : 0

  name_prefix = "${var.name}-"
  description = "Cluster parameters for ${var.name}"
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

# Aurora Cluster: спільне сховище, endpoints, резервні копії
resource "aws_rds_cluster" "main" {
  count = var.use_aurora ? 1 : 0

  cluster_identifier = var.name
  engine             = local.engine
  engine_version     = local.engine_version

  storage_encrypted = var.storage_encrypted
  kms_key_id        = var.kms_key_id

  database_name               = var.db_name
  master_username             = var.username
  master_password             = var.password
  manage_master_user_password = local.manage_password ? true : null
  port                        = local.port

  db_subnet_group_name            = aws_db_subnet_group.main.name
  vpc_security_group_ids          = [aws_security_group.main.id]
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.main[0].name

  # AWS приймає цей параметр лише разом з оновленням мажорної версії
  db_instance_parameter_group_name = var.allow_major_version_upgrade ? aws_db_parameter_group.main.name : null

  backup_retention_period         = var.backup_retention_period
  copy_tags_to_snapshot           = true
  deletion_protection             = var.deletion_protection
  skip_final_snapshot             = var.skip_final_snapshot
  final_snapshot_identifier       = local.final_snapshot_identifier
  enabled_cloudwatch_logs_exports = var.cloudwatch_logs_exports

  apply_immediately           = var.apply_immediately
  allow_major_version_upgrade = var.allow_major_version_upgrade

  tags = local.tags

  lifecycle {
    precondition {
      condition     = var.backup_retention_period >= 1
      error_message = "Для Aurora backup_retention_period має бути щонайменше 1."
    }
  }
}

# Інстанси Aurora: перший створений стає writer, решта — reader
resource "aws_rds_cluster_instance" "main" {
  count = local.aurora_instance_count

  identifier         = "${var.name}-${count.index + 1}"
  cluster_identifier = aws_rds_cluster.main[0].id
  engine             = aws_rds_cluster.main[0].engine
  engine_version     = aws_rds_cluster.main[0].engine_version
  instance_class     = local.instance_class

  # Пріоритет перемикання: інстанс 1 — найвищий
  promotion_tier = min(count.index, 15)

  db_subnet_group_name    = aws_db_subnet_group.main.name
  db_parameter_group_name = aws_db_parameter_group.main.name
  publicly_accessible     = var.publicly_accessible

  copy_tags_to_snapshot      = true
  apply_immediately          = var.apply_immediately
  auto_minor_version_upgrade = var.auto_minor_version_upgrade

  tags = merge(local.tags, { Name = "${var.name}-${count.index + 1}" })

  lifecycle {
    precondition {
      condition     = !can(regex("\\.(micro|small)$", local.instance_class))
      error_message = "Aurora не підтримує класи micro та small. Найменший варіант — db.t4g.medium."
    }
  }
}
