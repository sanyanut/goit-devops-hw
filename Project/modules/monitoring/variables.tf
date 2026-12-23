variable "namespace" {
  description = "Namespace для Prometheus і Grafana"
  type        = string
  default     = "monitoring"
}

variable "chart_version" {
  description = "Версія Helm-чарта prometheus-community/kube-prometheus-stack"
  type        = string
  default     = "96.9.4"
}

variable "prometheus_retention" {
  description = "Скільки часу Prometheus зберігає метрики"
  type        = string
  default     = "2d"
}

variable "app_namespace" {
  description = "Namespace застосунку, метрики якого показує dashboard"
  type        = string
}
