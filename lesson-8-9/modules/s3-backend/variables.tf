variable "bucket_name" {
  description = "Глобально унікальна назва S3-бакета для Terraform-стейтів"
  type        = string
}

variable "table_name" {
  description = "Назва таблиці DynamoDB для блокування стейтів"
  type        = string
  default     = "terraform-locks"
}

variable "force_destroy" {
  description = "Дозволити видалення бакета разом з усіма версіями об'єктів (для навчального середовища)"
  type        = bool
  default     = true
}
