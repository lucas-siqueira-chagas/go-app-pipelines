# EN-US: Applied once per account and cluster, before any app: the GitHub Actions OIDC provider
# and the cluster add-ons the go-app chart relies on (metrics-server for the HPA, EBS CSI for
# apps that keep data on volumes).
# PT-BR: Aplicado uma vez por conta e cluster, antes de qualquer aplicação: o provider OIDC do
# GitHub Actions e os add-ons do cluster de que o chart go-app depende (metrics-server para o
# HPA, EBS CSI para aplicações que guardam dados em volumes).

# EN-US: Shared partition and tags.
# PT-BR: Partição e tags compartilhadas.
data "aws_partition" "current" {}

locals {
  partition = data.aws_partition.current.partition
  tags = merge(var.tags, {
    ManagedBy = "Terraform"
    Project   = "go-app-pipelines"
  })
}

# ---------------------------------------------------------------------------
# EN-US: GitHub Actions OIDC provider: no AWS access keys stored in GitHub. One per account.
# PT-BR: Provider OIDC do GitHub Actions: nenhuma chave da AWS guardada no GitHub. Um por conta.
# ---------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # EN-US: AWS no longer checks these for GitHub, but older providers require the field.
  # PT-BR: A AWS não confere mais esses valores para o GitHub, mas providers antigos exigem o campo.
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
  tags = local.tags
}

# ---------------------------------------------------------------------------
# EN-US: EBS CSI driver with credentials through EKS Pod Identity (the eks-pod-identity-agent
# add-on is installed by the kubernetes-aws-opentofu EKS module).
# PT-BR: Driver EBS CSI com credenciais pelo EKS Pod Identity (o add-on eks-pod-identity-agent
# é instalado pelo módulo EKS do kubernetes-aws-opentofu).
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "pod_identity_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ebs_csi" {
  count = var.install_ebs_csi_driver ? 1 : 0

  name               = "${var.cluster_name}-ebs-csi"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_assume.json
  tags               = local.tags
}

# EN-US: AWS managed policy for creating, attaching and deleting EBS volumes.
# PT-BR: Política gerenciada da AWS para criar, anexar e apagar volumes EBS.
resource "aws_iam_role_policy_attachment" "ebs_csi" {
  count = var.install_ebs_csi_driver ? 1 : 0

  role       = aws_iam_role.ebs_csi[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

# EN-US: Ties the role to the driver controller service account before the add-on starts.
# PT-BR: Liga a role à service account do controller do driver antes de o add-on subir.
resource "aws_eks_pod_identity_association" "ebs_csi" {
  count = var.install_ebs_csi_driver ? 1 : 0

  cluster_name    = var.cluster_name
  namespace       = "kube-system"
  service_account = "ebs-csi-controller-sa"
  role_arn        = aws_iam_role.ebs_csi[0].arn
  tags            = local.tags
}

resource "aws_eks_addon" "ebs_csi" {
  count = var.install_ebs_csi_driver ? 1 : 0

  cluster_name                = var.cluster_name
  addon_name                  = "aws-ebs-csi-driver"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  tags                        = local.tags

  depends_on = [
    aws_eks_pod_identity_association.ebs_csi,
    aws_iam_role_policy_attachment.ebs_csi,
  ]
}

# EN-US: CPU and memory metrics for the HPA (EKS community add-on).
# PT-BR: Métricas de CPU e memória para o HPA (add-on da comunidade no EKS).
resource "aws_eks_addon" "metrics_server" {
  count = var.install_metrics_server ? 1 : 0

  cluster_name                = var.cluster_name
  addon_name                  = "metrics-server"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  tags                        = local.tags
}
