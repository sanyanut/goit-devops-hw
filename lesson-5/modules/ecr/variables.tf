variable "ecr_name" {
  description = "Назва ECR-репозиторію"
  type        = string
}

variable "scan_on_push" {
  description = "Автоматично сканувати образи на вразливості при push"
  type        = bool
  default     = true
}

variable "image_tag_mutability" {
  description = "Чи можна перезаписувати теги образів: MUTABLE або IMMUTABLE"
  type        = string
  default     = "MUTABLE"
}

variable "force_delete" {
  description = "Дозволити видалення репозиторію разом з образами (для навчального середовища)"
  type        = bool
  default     = true
}

variable "max_image_count" {
  description = "Скільки останніх образів зберігати в репозиторії"
  type        = number
  default     = 10
}
