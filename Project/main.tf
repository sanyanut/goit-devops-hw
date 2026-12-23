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
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "aws" {
  region = local.region

  default_tags {
    tags = {
      Project   = local.project
      ManagedBy = "terraform"
    }
  }
}

locals {
  region       = "us-west-2"
  project      = "final-project"
  cluster_name = "${local.project}-eks"
  app_name     = "django-app"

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
  bucket_name = "sanyanut-tfstate-final-project-usw2"
  table_name  = "sanyanut-terraform-locks-final-project"
}

# Підключаємо модуль VPC (з тегами підмереж для EKS-балансувальників)
module "vpc" {
  source             = "./modules/vpc"
  vpc_cidr_block     = "10.0.0.0/16"
  public_subnets     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
  private_subnets    = ["10.0.4.0/24", "10.0.5.0/24", "10.0.6.0/24"]
  availability_zones = ["us-west-2a", "us-west-2b", "us-west-2c"]
  vpc_name           = "${local.project}-vpc"
  cluster_name       = local.cluster_name
}

# Підключаємо модуль ECR
module "ecr" {
  source       = "./modules/ecr"
  ecr_name     = "${local.project}-django-app"
  scan_on_push = true
}

# Підключаємо модуль EKS
module "eks" {
  source             = "./modules/eks"
  cluster_name       = local.cluster_name
  cluster_version    = "1.35"
  private_subnet_ids = module.vpc.private_subnet_ids
  public_subnet_ids  = module.vpc.public_subnet_ids

  # Звідки доступний публічний endpoint Kubernetes API
  public_access_cidrs = var.eks_public_access_cidrs

  # Якщо користувачу заборонено iam:CreateRole — вкажіть ARN уже існуючих ролей
  cluster_role_arn = var.eks_cluster_role_arn
  node_role_arn    = var.eks_node_role_arn

  # OIDC-провайдер і роль для EBS CSI driver
  enable_irsa = var.enable_irsa

  # Диски потрібні лише Jenkins; без IAM-прав на EBS add-on не стає активним
  enable_ebs_csi_driver = var.jenkins_persistence_enabled

  node_instance_types = ["t3.medium"]
  node_desired_size   = 3 # Jenkins + агенти, Argo CD, моніторинг і застосунок
  node_min_size       = 1
  node_max_size       = 4
}

# Підключаємо модуль RDS: звичайна RDS або Aurora залежно від db_use_aurora
resource "random_password" "db" {
  length  = 32
  special = false
}

module "rds" {
  source = "./modules/rds"
  name   = local.project

  use_aurora     = var.db_use_aurora
  engine         = "postgres"
  engine_version = var.db_engine_version
  instance_class = var.db_instance_class
  multi_az       = var.db_multi_az

  db_name  = "django_db"
  username = "django"
  # Пароль задаємо самі, бо пароль, яким керує RDS, періодично змінюється,
  # і копія в Kubernetes Secret застаріла б
  password = random_password.db.result

  # Порт БД відкритий лише для security group кластера (її мають усі ноди EKS)
  vpc_id                     = module.vpc.vpc_id
  subnet_ids                 = module.vpc.private_subnet_ids
  allowed_security_group_ids = [module.eks.cluster_security_group_id]

  # Навчальне середовище: БД має видалятися через terraform destroy без зайвих кроків.
  # Для продакшну приберіть ці рядки — безпечні значення є у модулі за замовчуванням
  deletion_protection     = false
  skip_final_snapshot     = true
  backup_retention_period = 1
  apply_immediately       = true
}

# Namespace застосунку і секрет із доступом до БД. Секрет створює Terraform,
# тому паролів немає ні в Git, ні в Helm-чарті
resource "kubernetes_namespace_v1" "app" {
  metadata {
    name = local.app_name
  }

  depends_on = [module.eks]
}

resource "random_password" "django_secret_key" {
  length = 50
}

resource "kubernetes_secret_v1" "app" {
  metadata {
    name      = "${local.app_name}-secret"
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }

  data = {
    DJANGO_SECRET_KEY = random_password.django_secret_key.result
    POSTGRES_HOST     = module.rds.endpoint
    POSTGRES_PORT     = tostring(module.rds.port)
    POSTGRES_DB       = module.rds.db_name
    POSTGRES_USER     = module.rds.username
    POSTGRES_PASSWORD = random_password.db.result
  }
}

# Підключаємо модуль моніторингу: Prometheus і Grafana
module "monitoring" {
  source        = "./modules/monitoring"
  app_namespace = kubernetes_namespace_v1.app.metadata[0].name

  depends_on = [module.eks]
}

# Підключаємо модуль Jenkins
module "jenkins" {
  source       = "./modules/jenkins"
  cluster_name = module.eks.cluster_name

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
  jenkinsfile_path   = "Project/Django/Jenkinsfile"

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
  source = "./modules/argo_cd"

  applications = [
    {
      name            = local.app_name
      namespace       = local.app_name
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

  # Секрет із доступом до БД і CRD PodMonitor мають існувати до першої синхронізації
  depends_on = [module.eks, module.monitoring, kubernetes_secret_v1.app]
}
