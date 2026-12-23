locals {
  release_name          = "jenkins"
  agent_service_account = "jenkins-agent"
  storage_class         = "jenkins-gp3"
}

resource "kubernetes_namespace_v1" "jenkins" {
  metadata {
    name = var.namespace
  }
}

############################################
# IAM-роль для Kubernetes-агентів (IRSA): Kaniko пушить в ECR без статичних ключів
############################################
resource "aws_iam_role" "agent" {
  count = var.enable_irsa ? 1 : 0

  name = "${var.cluster_name}-jenkins-agent-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Federated = var.oidc_provider_arn }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${var.oidc_provider}:aud" = "sts.amazonaws.com"
            "${var.oidc_provider}:sub" = "system:serviceaccount:${var.namespace}:${local.agent_service_account}"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "agent_ecr" {
  count = var.enable_irsa ? 1 : 0

  name = "ecr-push"
  role = aws_iam_role.agent[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
        ]
        Resource = var.ecr_repository_arn
      }
    ]
  })
}

############################################
# Секрети
############################################
# GitHub token: через JCasC стає Jenkins credentials "github-token"
resource "kubernetes_secret_v1" "github" {
  metadata {
    name      = "jenkins-github"
    namespace = kubernetes_namespace_v1.jenkins.metadata[0].name
  }

  data = {
    username = var.github_username
    token    = var.github_token
  }
}

# Запасний варіант для акаунтів без iam:CreateRole: тимчасовий пароль до ECR (діє 12 годин)
# від імені користувача, який запускає Terraform. Кожен terraform apply оновлює його
data "aws_ecr_authorization_token" "push" {
  count = var.enable_irsa ? 0 : 1
}

resource "kubernetes_secret_v1" "ecr_auth" {
  count = var.enable_irsa ? 0 : 1

  metadata {
    name      = "jenkins-ecr-auth"
    namespace = kubernetes_namespace_v1.jenkins.metadata[0].name
  }

  data = {
    "config.json" = jsonencode({
      auths = {
        (split("/", var.ecr_repository_url)[0]) = {
          auth = data.aws_ecr_authorization_token.push[0].authorization_token
        }
      }
    })
  }
}

############################################
# Диск для JENKINS_HOME
############################################
resource "kubernetes_storage_class_v1" "gp3" {
  count = var.persistence_enabled ? 1 : 0

  metadata {
    name = local.storage_class
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  volume_binding_mode    = "WaitForFirstConsumer" # диск створюється в зоні ноди, де запущено под
  allow_volume_expansion = true

  parameters = {
    type      = "gp3"
    encrypted = "true"
  }
}

############################################
# Jenkins
############################################
resource "helm_release" "jenkins" {
  name       = local.release_name
  namespace  = kubernetes_namespace_v1.jenkins.metadata[0].name
  repository = "https://charts.jenkins.io"
  chart      = "jenkins"
  version    = var.chart_version

  # Перший старт завантажує плагіни
  timeout = 900

  values = [
    templatefile("${path.module}/values.yaml", {
      allowed_cidrs         = jsonencode(var.allowed_cidrs)
      persistence_enabled   = var.persistence_enabled
      persistence_size      = var.persistence_size
      storage_class         = local.storage_class
      github_secret_name    = kubernetes_secret_v1.github.metadata[0].name
      agent_service_account = local.agent_service_account
      agent_annotations     = jsonencode(var.enable_irsa ? { "eks.amazonaws.com/role-arn" = aws_iam_role.agent[0].arn } : {})
      aws_region            = var.aws_region
      ecr_repository_url    = var.ecr_repository_url
      source_repo_url       = var.source_repo_url
      source_repo_branch    = var.source_repo_branch
      jenkinsfile_path      = var.jenkinsfile_path
      gitops_repo_url       = var.gitops_repo_url
      gitops_repo_branch    = var.gitops_repo_branch
      gitops_chart_path     = var.gitops_chart_path
    })
  ]

  depends_on = [
    kubernetes_storage_class_v1.gp3,
    aws_iam_role_policy.agent_ecr,
  ]
}

# Дані для outputs: адреса балансувальника та згенерований чартом пароль
data "kubernetes_service_v1" "jenkins" {
  metadata {
    name      = local.release_name
    namespace = var.namespace
  }

  depends_on = [helm_release.jenkins]
}

data "kubernetes_secret_v1" "admin" {
  metadata {
    name      = local.release_name
    namespace = var.namespace
  }

  depends_on = [helm_release.jenkins]
}
