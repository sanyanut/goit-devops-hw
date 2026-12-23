output "namespace" {
  description = "Namespace моніторингу"
  value       = kubernetes_namespace_v1.monitoring.metadata[0].name
}

output "grafana_port_forward_command" {
  description = "Команда для доступу до Grafana на http://localhost:3000"
  value       = "kubectl port-forward svc/grafana 3000:80 -n ${var.namespace}"
}

output "grafana_admin_password" {
  description = "Пароль адміністратора Grafana (логін admin)"
  value       = random_password.grafana_admin.result
  sensitive   = true
}

output "prometheus_port_forward_command" {
  description = "Команда для доступу до Prometheus на http://localhost:9090"
  value       = "kubectl port-forward svc/kube-prometheus-stack-prometheus 9090:9090 -n ${var.namespace}"
}
