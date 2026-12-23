# Звичайна RDS instance (use_aurora = false)
resource "aws_db_instance" "main" {
  count = var.use_aurora ? 0 : 1

  identifier     = var.name
  engine         = local.engine
  engine_version = local.engine_version
  instance_class = local.instance_class
  multi_az       = var.multi_az

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = var.storage_type
  storage_encrypted     = var.storage_encrypted
  kms_key_id            = var.kms_key_id

  db_name                     = var.db_name
  username                    = var.username
  password                    = var.password
  manage_master_user_password = local.manage_password ? true : null
  port                        = local.port

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.main.id]
  parameter_group_name   = aws_db_parameter_group.main.name
  publicly_accessible    = var.publicly_accessible

  backup_retention_period         = var.backup_retention_period
  copy_tags_to_snapshot           = true
  deletion_protection             = var.deletion_protection
  skip_final_snapshot             = var.skip_final_snapshot
  final_snapshot_identifier       = local.final_snapshot_identifier
  enabled_cloudwatch_logs_exports = var.cloudwatch_logs_exports

  apply_immediately           = var.apply_immediately
  auto_minor_version_upgrade  = var.auto_minor_version_upgrade
  allow_major_version_upgrade = var.allow_major_version_upgrade

  tags = local.tags
}
