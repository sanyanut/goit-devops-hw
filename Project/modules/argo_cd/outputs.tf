output "namespace" {
  description = "Namespace Argo CD"
  value       = var.namespace
}

output "hostname" {
  description = "Адреса Argo CD усередині кластера"
  value       = "argocd-server.${var.namespace}.svc.cluster.local"
}

output "port_forward_command" {
  description = "Команда для доступу до Argo CD на https://localhost:8081"
  value       = "kubectl port-forward svc/argocd-server 8081:443 -n ${var.namespace}"
}

output "admin_username" {
  description = "Логін адміністратора Argo CD"
  value       = "admin"
}

output "initial_admin_password" {
  description = "Початковий пароль адміністратора Argo CD"
  value       = try(data.kubernetes_secret_v1.initial_admin.data["password"], null)
  sensitive   = true
}
