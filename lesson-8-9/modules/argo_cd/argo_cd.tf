############################################
# Argo CD
############################################
resource "helm_release" "argo_cd" {
  name             = "argocd"
  namespace        = var.namespace
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.chart_version
  timeout          = 900

  values = [
    file("${path.module}/values.yaml"),
    yamlencode({
      server = {
        service = {
          loadBalancerSourceRanges = var.allowed_cidrs
        }
      }
    }),
  ]
}

############################################
# Applications і repositories — локальний чарт ./charts.
# Окремий реліз, бо CRD Application з'являється лише після встановлення Argo CD
############################################
resource "helm_release" "apps" {
  name      = "argocd-apps"
  namespace = var.namespace
  chart     = "${path.module}/charts"

  values = [
    yamlencode({
      applications = var.applications
      repositories = var.repositories
    })
  ]

  depends_on = [helm_release.argo_cd]
}

# Дані для outputs: адреса балансувальника та початковий пароль
data "kubernetes_service_v1" "server" {
  metadata {
    name      = "argocd-server"
    namespace = var.namespace
  }

  depends_on = [helm_release.argo_cd]
}

data "kubernetes_secret_v1" "initial_admin" {
  metadata {
    name      = "argocd-initial-admin-secret"
    namespace = var.namespace
  }

  depends_on = [helm_release.argo_cd]
}
