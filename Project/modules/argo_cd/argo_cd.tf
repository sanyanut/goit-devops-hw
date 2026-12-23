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

  values = [file("${path.module}/values.yaml")]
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

# Початковий пароль для outputs
data "kubernetes_secret_v1" "initial_admin" {
  metadata {
    name      = "argocd-initial-admin-secret"
    namespace = var.namespace
  }

  depends_on = [helm_release.argo_cd]
}
