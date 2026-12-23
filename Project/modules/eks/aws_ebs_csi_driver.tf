############################################
# IRSA: OIDC-провайдер кластера.
# Дозволяє подам отримувати IAM-ролі через ServiceAccount
############################################
locals {
  oidc_issuer   = aws_eks_cluster.main.identity[0].oidc[0].issuer
  oidc_provider = replace(local.oidc_issuer, "https://", "")
}

resource "aws_iam_openid_connect_provider" "main" {
  count = var.enable_irsa ? 1 : 0

  url            = local.oidc_issuer
  client_id_list = ["sts.amazonaws.com"]

  tags = {
    Name = "${var.cluster_name}-oidc"
  }
}

############################################
# IAM-роль для EBS CSI driver
############################################
resource "aws_iam_role" "ebs_csi" {
  count = var.enable_irsa && var.enable_ebs_csi_driver ? 1 : 0

  name = "${var.cluster_name}-ebs-csi-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Federated = aws_iam_openid_connect_provider.main[0].arn }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.oidc_provider}:aud" = "sts.amazonaws.com"
            "${local.oidc_provider}:sub" = "system:serviceaccount:kube-system:ebs-csi-controller-sa"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  count = var.enable_irsa && var.enable_ebs_csi_driver ? 1 : 0

  role       = aws_iam_role.ebs_csi[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

############################################
# Add-on EBS CSI driver — створює EBS-диски для PersistentVolumeClaim
############################################
resource "aws_eks_addon" "ebs_csi" {
  count = var.enable_ebs_csi_driver ? 1 : 0

  cluster_name = aws_eks_cluster.main.name
  addon_name   = "aws-ebs-csi-driver"

  # Без IRSA драйвер використовує IAM-роль ноди: вона повинна мати AmazonEBSCSIDriverPolicy
  service_account_role_arn = try(aws_iam_role.ebs_csi[0].arn, null)

  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  depends_on = [
    aws_eks_node_group.main,
    aws_iam_role_policy_attachment.ebs_csi,
  ]
}
