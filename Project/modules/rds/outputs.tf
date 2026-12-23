output "endpoint" {
  description = "Адреса для читання та запису (без порту): RDS instance або writer Aurora"
  value       = var.use_aurora ? one(aws_rds_cluster.main[*].endpoint) : one(aws_db_instance.main[*].address)
}

output "reader_endpoint" {
  description = "Адреса для читання Aurora (null для звичайної RDS)"
  value       = one(aws_rds_cluster.main[*].reader_endpoint)
}

output "port" {
  description = "Порт БД"
  value       = local.port
}

output "db_name" {
  description = "Назва початкової бази даних"
  value       = var.db_name
}

output "username" {
  description = "Логін головного користувача"
  value       = var.username
}

output "master_user_secret_arn" {
  description = "ARN секрету з паролем у Secrets Manager (null, якщо пароль задано вручну)"
  value = try(
    var.use_aurora ? aws_rds_cluster.main[0].master_user_secret[0].secret_arn : aws_db_instance.main[0].master_user_secret[0].secret_arn,
    null
  )
}

output "identifier" {
  description = "Ідентифікатор RDS instance або Aurora Cluster"
  value       = var.use_aurora ? one(aws_rds_cluster.main[*].cluster_identifier) : one(aws_db_instance.main[*].identifier)
}

output "engine" {
  description = "Фактичний engine"
  value       = local.engine
}

output "engine_version" {
  description = "Фактична версія СУБД"
  value       = var.use_aurora ? one(aws_rds_cluster.main[*].engine_version_actual) : one(aws_db_instance.main[*].engine_version_actual)
}

output "instance_class" {
  description = "Клас інстансу"
  value       = local.instance_class
}

output "security_group_id" {
  description = "ID security group БД"
  value       = aws_security_group.main.id
}

output "subnet_group_name" {
  description = "Назва DB Subnet Group"
  value       = aws_db_subnet_group.main.name
}

output "parameter_group_name" {
  description = "Назва parameter group інстансу"
  value       = aws_db_parameter_group.main.name
}

output "cluster_parameter_group_name" {
  description = "Назва parameter group кластера Aurora (null для звичайної RDS)"
  value       = one(aws_rds_cluster_parameter_group.main[*].name)
}
