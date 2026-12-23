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

# Застосунок
output "app_url_command" {
  description = "Команда, що показує адресу балансувальника Django"
  value       = "kubectl get svc ${local.app_name} -n ${local.app_name} -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'"
}

# Jenkins, Argo CD і Grafana доступні лише через kubectl port-forward
output "jenkins_port_forward" {
  description = "Доступ до Jenkins: http://localhost:8080"
  value       = module.jenkins.port_forward_command
}

output "jenkins_admin_password" {
  description = "Пароль адміністратора Jenkins (логін admin)"
  value       = module.jenkins.admin_password
  sensitive   = true
}

output "argocd_port_forward" {
  description = "Доступ до Argo CD: https://localhost:8081"
  value       = module.argo_cd.port_forward_command
}

output "argocd_admin_password" {
  description = "Початковий пароль адміністратора Argo CD (логін admin)"
  value       = module.argo_cd.initial_admin_password
  sensitive   = true
}

output "grafana_port_forward" {
  description = "Доступ до Grafana: http://localhost:3000"
  value       = module.monitoring.grafana_port_forward_command
}

output "grafana_admin_password" {
  description = "Пароль адміністратора Grafana (логін admin)"
  value       = module.monitoring.grafana_admin_password
  sensitive   = true
}

output "prometheus_port_forward" {
  description = "Доступ до Prometheus: http://localhost:9090"
  value       = module.monitoring.prometheus_port_forward_command
}
