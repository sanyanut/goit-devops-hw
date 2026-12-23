# S3 + DynamoDB
output "s3_bucket_name" {
  description = "Назва S3-бакета для стейтів"
  value       = module.s3_backend.s3_bucket_name
}

output "s3_bucket_url" {
  description = "URL S3-бакета для стейтів"
  value       = module.s3_backend.s3_bucket_url
}

output "dynamodb_table_name" {
  description = "Назва таблиці DynamoDB для блокування стейтів"
  value       = module.s3_backend.dynamodb_table_name
}

# VPC
output "vpc_id" {
  description = "ID створеної VPC"
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "ID публічних підмереж"
  value       = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  description = "ID приватних підмереж"
  value       = module.vpc.private_subnet_ids
}

output "internet_gateway_id" {
  description = "ID Internet Gateway"
  value       = module.vpc.internet_gateway_id
}

output "nat_gateway_id" {
  description = "ID NAT Gateway"
  value       = module.vpc.nat_gateway_id
}

# ECR
output "ecr_repository_url" {
  description = "URL репозиторію ECR"
  value       = module.ecr.repository_url
}

# EKS
output "eks_cluster_name" {
  description = "Назва EKS-кластера"
  value       = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  description = "Endpoint API-сервера Kubernetes"
  value       = module.eks.cluster_endpoint
}

output "eks_node_group_name" {
  description = "Назва managed node group"
  value       = module.eks.node_group_name
}

output "kubeconfig_command" {
  description = "Команда для налаштування kubectl"
  value       = "aws eks update-kubeconfig --region ${local.region} --name ${module.eks.cluster_name}"
}

# RDS
output "db_endpoint" {
  description = "Адреса БД для читання та запису"
  value       = module.rds.endpoint
}

output "db_reader_endpoint" {
  description = "Адреса Aurora для читання (null для звичайної RDS)"
  value       = module.rds.reader_endpoint
}

output "db_port" {
  description = "Порт БД"
  value       = module.rds.port
}

output "db_engine" {
  description = "Engine і фактична версія БД"
  value       = "${module.rds.engine} ${module.rds.engine_version}"
}

output "db_secret_arn" {
  description = "ARN секрету Secrets Manager з логіном і паролем БД"
  value       = module.rds.master_user_secret_arn
}

# Jenkins
output "jenkins_url" {
  description = "URL Jenkins"
  value       = module.jenkins.url
}

output "jenkins_admin_password" {
  description = "Пароль адміністратора Jenkins (логін admin)"
  value       = module.jenkins.admin_password
  sensitive   = true
}

# Argo CD
output "argocd_url" {
  description = "URL Argo CD"
  value       = module.argo_cd.hostname == null ? null : "https://${module.argo_cd.hostname}"
}

output "argocd_admin_password" {
  description = "Початковий пароль адміністратора Argo CD (логін admin)"
  value       = module.argo_cd.initial_admin_password
  sensitive   = true
}
