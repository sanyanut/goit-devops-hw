# Бекенд для зберігання стейту в S3 із блокуванням через DynamoDB.
# Бакет і таблиця створюються модулем s3-backend цього ж проєкту, тому під час
# першого запуску цей блок треба закоментувати (див. README.md → "Перший запуск").
terraform {
  backend "s3" {
    bucket         = "sanyanut-tfstate-lesson-db-module-usw2"
    key            = "lesson-db-module/terraform.tfstate"
    region         = "us-west-2"
    dynamodb_table = "sanyanut-terraform-locks-lesson-db-module"
    encrypt        = true
  }
}
