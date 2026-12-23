resource "kubernetes_namespace_v1" "monitoring" {
  metadata {
    name = var.namespace
  }
}

resource "random_password" "grafana_admin" {
  length  = 24
  special = false
}

############################################
# kube-prometheus-stack: Prometheus Operator, Prometheus, Grafana,
# node-exporter і kube-state-metrics зі стандартними dashboards для Kubernetes
############################################
resource "helm_release" "kube_prometheus_stack" {
  name       = "kube-prometheus-stack"
  namespace  = kubernetes_namespace_v1.monitoring.metadata[0].name
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = var.chart_version
  timeout    = 900

  values = [
    file("${path.module}/values.yaml"),
    yamlencode({
      grafana    = { adminPassword = random_password.grafana_admin.result }
      prometheus = { prometheusSpec = { retention = var.prometheus_retention } }
    }),
  ]
}

############################################
# Dashboard застосунку: sidecar Grafana знаходить ConfigMap за міткою grafana_dashboard
############################################
resource "kubernetes_config_map_v1" "django_dashboard" {
  metadata {
    name      = "grafana-dashboard-django-app"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
    labels    = { grafana_dashboard = "1" }
  }

  data = {
    "django-app.json" = replace(file("${path.module}/dashboards/django-app.json"), "__APP_NAMESPACE__", var.app_namespace)
  }
}
