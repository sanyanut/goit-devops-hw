# Самі провайдери налаштовуються в кореневому main.tf і передаються модулю автоматично.
# Провайдери всередині модуля не дозволили б використати depends_on = [module.eks]
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }
}
