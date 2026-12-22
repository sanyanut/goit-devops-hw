output "namespace" {
  description = "Namespace Argo CD"
  value       = var.namespace
}

output "hostname" {
  description = "Адреса балансувальника Argo CD"
  value       = try(data.kubernetes_service_v1.server.status[0].load_balancer[0].ingress[0].hostname, null)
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
