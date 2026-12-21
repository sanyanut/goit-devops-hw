locals {
  # Якщо передано ARN готової ролі — використовуємо її, інакше створюємо свою
  create_cluster_role = var.cluster_role_arn == null
  create_node_role    = var.node_role_arn == null
  cluster_role_arn    = local.create_cluster_role ? aws_iam_role.cluster[0].arn : var.cluster_role_arn
  node_role_arn       = local.create_node_role ? aws_iam_role.node[0].arn : var.node_role_arn
}

############################################
# IAM-роль для control plane EKS
############################################
resource "aws_iam_role" "cluster" {
  count = local.create_cluster_role ? 1 : 0

  name = "${var.cluster_name}-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "eks.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Name = "${var.cluster_name}-cluster-role"
  }
}

resource "aws_iam_role_policy_attachment" "cluster_policy" {
  count = local.create_cluster_role ? 1 : 0

  role       = aws_iam_role.cluster[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

############################################
# EKS-кластер у вже існуючій VPC
############################################
resource "aws_eks_cluster" "main" {
  name     = var.cluster_name
  version  = var.cluster_version
  role_arn = local.cluster_role_arn

  # В Auto Mode AWS сам керує нодами, мережею (VPC CNI), балансувальниками й дисками,
  # тому self-managed add-ons не встановлюються
  bootstrap_self_managed_addons = !var.auto_mode

  vpc_config {
    # Control plane отримує мережеві інтерфейси в підмережах VPC.
    # В Auto Mode — лише приватні: у них AWS запускає ноди (вихід через NAT),
    # а балансувальники шукає за тегами kubernetes.io/role/elb у публічних
    subnet_ids              = var.auto_mode ? var.private_subnet_ids : concat(var.private_subnet_ids, var.public_subnet_ids)
    endpoint_public_access  = true # доступ kubectl з інтернету
    endpoint_private_access = true # доступ нод до API зсередини VPC
    public_access_cidrs     = var.public_access_cidrs
  }

  # Доступ через EKS Access Entries; користувач, що створює кластер,
  # автоматично отримує права cluster-admin (для kubectl)
  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = true
  }

  # --- EKS Auto Mode (вмикається змінною auto_mode) ---
  dynamic "compute_config" {
    for_each = var.auto_mode ? [1] : []
    content {
      enabled       = true
      node_pools    = ["general-purpose", "system"]
      node_role_arn = local.node_role_arn
    }
  }

  dynamic "kubernetes_network_config" {
    for_each = var.auto_mode ? [1] : []
    content {
      elastic_load_balancing {
        enabled = true
      }
    }
  }

  dynamic "storage_config" {
    for_each = var.auto_mode ? [1] : []
    content {
      block_storage {
        enabled = true
      }
    }
  }

  tags = {
    Name = var.cluster_name
  }

  depends_on = [aws_iam_role_policy_attachment.cluster_policy]
}

############################################
# IAM-роль для worker-нод
############################################
resource "aws_iam_role" "node" {
  count = local.create_node_role ? 1 : 0

  name = "${var.cluster_name}-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ec2.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Name = "${var.cluster_name}-node-role"
  }
}

# Політики для нод: реєстрація в кластері, мережа (VPC CNI), pull образів з ECR
resource "aws_iam_role_policy_attachment" "node" {
  for_each = local.create_node_role ? toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
  ]) : toset([])

  role       = aws_iam_role.node[0].name
  policy_arn = each.value
}

############################################
# Managed Node Group у приватних підмережах
# (не потрібна в Auto Mode — там ноди створює AWS)
############################################
resource "aws_eks_node_group" "main" {
  count = var.auto_mode ? 0 : 1

  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "${var.cluster_name}-nodes"
  node_role_arn   = local.node_role_arn
  subnet_ids      = var.private_subnet_ids # вихід в інтернет через NAT Gateway

  instance_types = var.node_instance_types
  capacity_type  = "ON_DEMAND"
  disk_size      = var.node_disk_size

  scaling_config {
    desired_size = var.node_desired_size
    min_size     = var.node_min_size
    max_size     = var.node_max_size
  }

  update_config {
    max_unavailable = 1
  }

  tags = {
    Name = "${var.cluster_name}-nodes"
  }

  # Під час видалення ноди мають зникнути раніше, ніж політики їхньої ролі
  depends_on = [aws_iam_role_policy_attachment.node]

  lifecycle {
    ignore_changes = [scaling_config[0].desired_size]
  }
}

############################################
# Add-ons EKS
############################################
# metrics-server потрібен для роботи HPA (kubectl top / метрики CPU подів)
resource "aws_eks_addon" "metrics_server" {
  count = var.enable_metrics_server ? 1 : 0

  cluster_name                = aws_eks_cluster.main.name
  addon_name                  = "metrics-server"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  # Поди add-on запускаються на нодах, тому чекаємо node group
  depends_on = [aws_eks_node_group.main]
}
