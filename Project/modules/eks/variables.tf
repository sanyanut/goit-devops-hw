variable "cluster_name" {
  description = "Назва EKS-кластера"
  type        = string
}

variable "cluster_version" {
  description = "Версія Kubernetes для кластера"
  type        = string
  default     = "1.35"
}

variable "private_subnet_ids" {
  description = "ID приватних підмереж (тут працюють worker-ноди)"
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "ID публічних підмереж (для зовнішніх LoadBalancer)"
  type        = list(string)
}

variable "public_access_cidrs" {
  description = "CIDR-блоки, з яких дозволено доступ до публічного API кластера"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "node_instance_types" {
  description = "Типи EC2-інстансів для worker-нод"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_disk_size" {
  description = "Розмір диска worker-ноди, ГБ"
  type        = number
  default     = 20
}

variable "node_desired_size" {
  description = "Бажана кількість worker-нод"
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Мінімальна кількість worker-нод"
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Максимальна кількість worker-нод"
  type        = number
  default     = 3
}

variable "enable_metrics_server" {
  description = "Встановити add-on metrics-server (потрібен для HPA)"
  type        = bool
  default     = true
}

variable "cluster_role_arn" {
  description = "ARN готової IAM-ролі для control plane (null — модуль створить роль сам)"
  type        = string
  default     = null
}

variable "node_role_arn" {
  description = "ARN готової IAM-ролі для worker-нод (null — модуль створить роль сам)"
  type        = string
  default     = null
}

variable "enable_irsa" {
  description = "Створити OIDC-провайдер та IAM-роль EBS CSI (IRSA). false — якщо користувачу заборонено iam:Create*"
  type        = bool
  default     = true
}

variable "enable_ebs_csi_driver" {
  description = "Встановити add-on aws-ebs-csi-driver (потрібен для PersistentVolume)"
  type        = bool
  default     = true
}
