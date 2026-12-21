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

variable "eks_auto_mode" {
  description = "Увімкнути EKS Auto Mode замість managed node group"
  type        = bool
  default     = false
}
