variable "namespace" {
  description = "Namespace для Jenkins"
  type        = string
  default     = "jenkins"
}

variable "chart_version" {
  description = "Версія Helm-чарта jenkins/jenkins"
  type        = string
  default     = "5.15.21"
}

variable "cluster_name" {
  description = "Назва EKS-кластера (префікс для IAM-ролі)"
  type        = string
}

# --- Доступ і зберігання ---

variable "allowed_cidrs" {
  description = "CIDR-блоки, з яких доступний веб-інтерфейс Jenkins"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "persistence_enabled" {
  description = "Зберігати JENKINS_HOME на EBS-диску (потрібен EBS CSI driver)"
  type        = bool
  default     = true
}

variable "persistence_size" {
  description = "Розмір диска JENKINS_HOME"
  type        = string
  default     = "8Gi"
}

# --- ECR ---

variable "aws_region" {
  description = "AWS-регіон ECR-репозиторію"
  type        = string
}

variable "ecr_repository_url" {
  description = "URL ECR-репозиторію, куди Kaniko пушить образ"
  type        = string
}

variable "ecr_repository_arn" {
  description = "ARN ECR-репозиторію (для IAM-політики)"
  type        = string
}

variable "enable_irsa" {
  description = "Створити IAM-роль для Jenkins-агентів (push в ECR без статичних ключів)"
  type        = bool
  default     = true
}

variable "oidc_provider_arn" {
  description = "ARN OIDC-провайдера кластера (потрібен, якщо enable_irsa = true)"
  type        = string
  default     = null
}

variable "oidc_provider" {
  description = "OIDC issuer кластера без https://"
  type        = string
  default     = null
}

variable "aws_access_key_id" {
  description = "Ключ AWS для push в ECR, якщо IRSA недоступний"
  type        = string
  default     = null
  sensitive   = true
}

variable "aws_secret_access_key" {
  description = "Секретний ключ AWS для push в ECR, якщо IRSA недоступний"
  type        = string
  default     = null
  sensitive   = true
}

# --- Git ---

variable "github_username" {
  description = "Користувач GitHub, від імені якого pipeline пушить у GitOps-репозиторій"
  type        = string
}

variable "github_token" {
  description = "GitHub token з правом запису (Contents: Read and write) у GitOps-репозиторій"
  type        = string
  sensitive   = true
}

variable "source_repo_url" {
  description = "Репозиторій із Dockerfile та Jenkinsfile"
  type        = string
}

variable "source_repo_branch" {
  description = "Гілка, з якої збирається образ"
  type        = string
}

variable "jenkinsfile_path" {
  description = "Шлях до Jenkinsfile у репозиторії з кодом"
  type        = string
}

variable "gitops_repo_url" {
  description = "GitOps-репозиторій із Helm-чартом, де pipeline оновлює тег образу"
  type        = string
}

variable "gitops_repo_branch" {
  description = "Гілка GitOps-репозиторію, у яку пушить pipeline"
  type        = string
  default     = "main"
}

variable "gitops_chart_path" {
  description = "Шлях до Helm-чарта в GitOps-репозиторії"
  type        = string
}
