variable "namespace" {
  description = "Namespace для Argo CD"
  type        = string
  default     = "argocd"
}

variable "chart_version" {
  description = "Версія Helm-чарта argo/argo-cd"
  type        = string
  default     = "10.20.13"
}

variable "allowed_cidrs" {
  description = "CIDR-блоки, з яких доступний веб-інтерфейс Argo CD"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "applications" {
  description = "Argo CD Applications: який чарт з якого репозиторію куди розгортати"
  type = list(object({
    name            = string
    namespace       = string
    repo_url        = string
    path            = string
    target_revision = optional(string, "main")
    value_files     = optional(list(string), ["values.yaml"])
  }))
  default = []
}

variable "repositories" {
  description = "Git-репозиторії для Argo CD (username/password — лише для приватних)"
  type = list(object({
    name     = string
    url      = string
    username = optional(string, "")
    password = optional(string, "")
  }))
  default = []
}
