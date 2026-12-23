output "namespace" {
  description = "Namespace Jenkins"
  value       = var.namespace
}

output "port_forward_command" {
  description = "Команда для доступу до Jenkins на http://localhost:8080"
  value       = "kubectl port-forward svc/${local.release_name} 8080:8080 -n ${var.namespace}"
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
