# Cluster add-ons the SmartGateway Helm chart (V13) expects to already exist.

# StorageClass "gp3": used by MySQL, DataSyncHub and Kafka (values-aws.yaml).
# EKS only ships "gp2" by default.
resource "kubernetes_storage_class_v1" "gp3" {
  metadata {
    name = "gp3"
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  # With ebs_kms_key_arn, the volumes are encrypted with the customer's KMS key
  parameters = merge(
    {
      type      = "gp3"
      encrypted = "true"
    },
    local.ebs_kms_key_arn != null ? { kmsKeyId = local.ebs_kms_key_arn } : {}
  )

  depends_on = [module.eks]
}

# AWS Load Balancer Controller: required for the NLBs (target-type ip) that the
# chart creates for the frontend, API gateway and AKHQ.
# Pinned to the version tested with the OneConnect charts. Before upgrading it,
# check that the IAM policy of module.lb_controller_irsa covers the new version.
resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.7.0"

  set {
    name  = "clusterName"
    value = module.eks.cluster_name
  }
  set {
    name  = "region"
    value = var.aws_region
  }
  set {
    name  = "vpcId"
    value = local.vpc_id
  }
  set {
    name  = "serviceAccount.name"
    value = "aws-load-balancer-controller"
  }
  set {
    name  = "serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
    value = module.lb_controller_irsa.iam_role_arn
  }

  depends_on = [module.eks]
}
