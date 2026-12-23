output "namespace" {
  description = "Namespace Jenkins"
  value       = var.namespace
}

output "url" {
  description = "URL веб-інтерфейсу Jenkins"
  value       = try("http://${data.kubernetes_service_v1.jenkins.status[0].load_balancer[0].ingress[0].hostname}", null)
}

output "admin_username" {
  description = "Логін адміністратора Jenkins"
  value       = "admin"
}

output "admin_password" {
  description = "Пароль адміністратора Jenkins"
  value       = try(data.kubernetes_secret_v1.admin.data["jenkins-admin-password"], null)
  sensitive   = true
}

output "agent_role_arn" {
  description = "ARN IAM-ролі Jenkins-агентів (null, якщо IRSA вимкнено)"
  value       = try(aws_iam_role.agent[0].arn, null)
}
