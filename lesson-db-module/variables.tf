variable "eks_cluster_role_arn" {
  description = "ARN існуючої IAM-ролі для EKS control plane (null — роль створює Terraform)"
  type        = string
  default     = null
}

variable "eks_node_role_arn" {
  description = "ARN існуючої IAM-ролі для worker-нод EKS (null — роль створює Terraform)"
  type        = string
  default     = null
}

variable "enable_irsa" {
  description = "Створювати OIDC-провайдер та IAM-ролі для EBS CSI і Jenkins-агентів. false — якщо заборонено iam:Create*"
  type        = bool
  default     = true
}

variable "ui_allowed_cidrs" {
  description = "CIDR-блоки, з яких доступні веб-інтерфейси Jenkins та Argo CD"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# --- База даних ---

variable "db_use_aurora" {
  description = "true — Aurora Cluster, false — звичайна RDS instance"
  type        = bool
  default     = false
}

variable "db_engine" {
  description = "СУБД: postgres або mysql"
  type        = string
  default     = "postgres"
}

variable "db_engine_version" {
  description = "Версія СУБД (null — версія за замовчуванням з модуля rds)"
  type        = string
  default     = null
}

variable "db_instance_class" {
  description = "Клас інстансу БД (null — db.t4g.micro для RDS, db.t4g.medium для Aurora)"
  type        = string
  default     = null
}

variable "db_multi_az" {
  description = "Висока доступність БД: резервна копія RDS або репліка Aurora в іншій зоні"
  type        = bool
  default     = false
}

# --- Jenkins ---

variable "jenkins_persistence_enabled" {
  description = "Встановити EBS CSI driver і зберігати дані Jenkins на EBS-диску. false — якщо роль нод не має прав на EBS"
  type        = bool
  default     = true
}

# --- Git ---

variable "github_username" {
  description = "Користувач GitHub для push у GitOps-репозиторій"
  type        = string
  default     = "sanyanut"
}

variable "github_token" {
  description = "GitHub token з правом Contents: Read and write на GitOps-репозиторій"
  type        = string
  sensitive   = true
}

variable "source_repo_url" {
  description = "Репозиторій із кодом застосунку, Dockerfile та Jenkinsfile"
  type        = string
  default     = "https://github.com/sanyanut/goit-devops-hw.git"
}

variable "source_repo_branch" {
  description = "Гілка, з якої Jenkins збирає образ"
  type        = string
  default     = "lesson-db-module"
}

variable "gitops_repo_url" {
  description = "Окремий репозиторій із Helm-чартом, за яким стежить Argo CD"
  type        = string
  default     = "https://github.com/sanyanut/goit-devops-hw-gitops.git"
}

variable "gitops_repo_branch" {
  description = "Гілка GitOps-репозиторію"
  type        = string
  default     = "main"
}

variable "gitops_repo_private" {
  description = "Чи приватний GitOps-репозиторій (тоді Argo CD читає його з github_token)"
  type        = bool
  default     = false
}
