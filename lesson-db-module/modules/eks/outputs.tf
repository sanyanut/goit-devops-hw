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
  description = "Назва managed node group"
  value       = aws_eks_node_group.main.node_group_name
}

output "node_role_arn" {
  description = "ARN IAM-ролі worker-нод"
  value       = local.node_role_arn
}

output "oidc_provider_arn" {
  description = "ARN OIDC-провайдера кластера (null, якщо IRSA вимкнено)"
  value       = try(aws_iam_openid_connect_provider.main[0].arn, null)
}

output "oidc_provider" {
  description = "OIDC issuer кластера без https:// (для trust policy IRSA-ролей)"
  value       = local.oidc_provider
}
