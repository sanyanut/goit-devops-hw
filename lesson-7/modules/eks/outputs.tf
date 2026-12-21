output "cluster_name" {
  description = "Назва EKS-кластера"
  value       = aws_eks_cluster.main.name
}

output "cluster_endpoint" {
  description = "Endpoint API-сервера Kubernetes"
  value       = aws_eks_cluster.main.endpoint
}

output "cluster_version" {
  description = "Версія Kubernetes"
  value       = aws_eks_cluster.main.version
}

output "cluster_arn" {
  description = "ARN EKS-кластера"
  value       = aws_eks_cluster.main.arn
}

output "cluster_certificate_authority_data" {
  description = "CA-сертифікат кластера (base64)"
  value       = aws_eks_cluster.main.certificate_authority[0].data
}

output "cluster_security_group_id" {
  description = "Security group, створена EKS для кластера"
  value       = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

output "node_group_name" {
  description = "Назва managed node group (в Auto Mode — null)"
  value       = try(aws_eks_node_group.main[0].node_group_name, null)
}

output "node_role_arn" {
  description = "ARN IAM-ролі worker-нод"
  value       = local.node_role_arn
}

output "auto_mode" {
  description = "Чи увімкнено EKS Auto Mode"
  value       = var.auto_mode
}
