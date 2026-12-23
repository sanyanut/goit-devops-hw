terraform {
  required_version = ">= 1.5.0"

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

provider "aws" {
  region = local.region
}

locals {
  region       = "us-west-2"
  cluster_name = "lesson-db-module-eks"

  private_subnets = ["10.0.4.0/24", "10.0.5.0/24", "10.0.6.0/24"]

  gitops_chart_path = "charts/django-app"

  # Kubernetes і Helm отримують тимчасовий токен EKS через AWS CLI
  eks_auth = {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--region", local.region, "--cluster-name", module.eks.cluster_name]
  }
}

provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)

  exec {
    api_version = local.eks_auth.api_version
    command     = local.eks_auth.command
    args        = local.eks_auth.args
  }
}

provider "helm" {
  kubernetes = {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
    exec                   = local.eks_auth
  }
}

# Підключаємо модуль S3 та DynamoDB
module "s3_backend" {
  source      = "./modules/s3-backend"
  bucket_name = "sanyanut-tfstate-lesson-db-module-usw2"
  table_name  = "sanyanut-terraform-locks-lesson-db-module"
}

# Підключаємо модуль VPC (з тегами підмереж для EKS-балансувальників)
module "vpc" {
  source             = "./modules/vpc"
  vpc_cidr_block     = "10.0.0.0/16"
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnets    = local.private_subnets
  availability_zones = ["us-west-2a", "us-west-2b", "us-west-2c"]
  vpc_name           = "lesson-db-module-vpc"
  cluster_name       = local.cluster_name
}

# Підключаємо модуль ECR
module "ecr" {
  source       = "./modules/ecr"
  ecr_name     = "lesson-db-module-django-app"
  scan_on_push = true
}

# Підключаємо модуль EKS
module "eks" {
  source             = "./modules/eks"
  cluster_name       = local.cluster_name
  cluster_version    = "1.35"
  private_subnet_ids = module.vpc.private_subnet_ids
  public_subnet_ids  = module.vpc.public_subnet_ids

  # Якщо користувачу заборонено iam:CreateRole — вкажіть ARN уже існуючих ролей
  cluster_role_arn = var.eks_cluster_role_arn
  node_role_arn    = var.eks_node_role_arn

  # OIDC-провайдер і роль для EBS CSI driver
  enable_irsa = var.enable_irsa

  # Диски потрібні лише Jenkins; без IAM-прав на EBS add-on не стає активним
  enable_ebs_csi_driver = var.jenkins_persistence_enabled

  node_instance_types = ["t3.medium"]
  node_desired_size   = 3 # Jenkins + агенти, Argo CD і застосунок
  node_min_size       = 1
  node_max_size       = 4
}

# Підключаємо модуль RDS: звичайна RDS або Aurora залежно від db_use_aurora
module "rds" {
  source = "./modules/rds"
  name   = "lesson-db-module"

  use_aurora     = var.db_use_aurora
  engine         = var.db_engine
  engine_version = var.db_engine_version
  instance_class = var.db_instance_class
  multi_az       = var.db_multi_az

  db_name  = "django_db"
  username = "django"

  # БД доступна лише з приватних підмереж, де працюють ноди EKS
  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.private_subnet_ids
  allowed_cidr_blocks = local.private_subnets

  # Навчальне середовище: БД має видалятися через terraform destroy без зайвих кроків.
  # Для продакшну приберіть ці рядки — безпечні значення є у модулі за замовчуванням
  deletion_protection     = false
  skip_final_snapshot     = true
  backup_retention_period = 1
  apply_immediately       = true
}

# Підключаємо модуль Jenkins
module "jenkins" {
  source       = "./modules/jenkins"
  cluster_name = module.eks.cluster_name

  allowed_cidrs       = var.ui_allowed_cidrs
  persistence_enabled = var.jenkins_persistence_enabled

  # Push образу в ECR
  aws_region         = local.region
  ecr_repository_url = module.ecr.repository_url
  ecr_repository_arn = module.ecr.repository_arn
  enable_irsa        = var.enable_irsa
  oidc_provider_arn  = module.eks.oidc_provider_arn
  oidc_provider      = module.eks.oidc_provider

  # Репозиторій із кодом і Jenkinsfile
  source_repo_url    = var.source_repo_url
  source_repo_branch = var.source_repo_branch
  jenkinsfile_path   = "lesson-db-module/Jenkinsfile"

  # Репозиторій із Helm-чартом, у якому pipeline оновлює тег
  gitops_repo_url    = var.gitops_repo_url
  gitops_repo_branch = var.gitops_repo_branch
  gitops_chart_path  = local.gitops_chart_path
  github_username    = var.github_username
  github_token       = var.github_token

  # Чекаємо на ноди та EBS CSI driver
  depends_on = [module.eks]
}

# Підключаємо модуль Argo CD
module "argo_cd" {
  source        = "./modules/argo_cd"
  allowed_cidrs = var.ui_allowed_cidrs

  applications = [
    {
      name            = "django-app"
      namespace       = "django-app"
      repo_url        = var.gitops_repo_url
      path            = local.gitops_chart_path
      target_revision = var.gitops_repo_branch
    }
  ]

  repositories = [
    {
      name     = "gitops"
      url      = var.gitops_repo_url
      username = var.gitops_repo_private ? var.github_username : ""
      password = var.gitops_repo_private ? var.github_token : ""
    }
  ]

  depends_on = [module.eks]
}
