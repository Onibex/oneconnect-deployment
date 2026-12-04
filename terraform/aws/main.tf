data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 3)

  # Option A (default): create a new VPC from vpc_cidr.
  # Option B: install in a VPC the customer already has (existing_vpc_id is set).
  use_existing_vpc = var.existing_vpc_id != ""

  # Option B: the control plane uses its own subnets if they are given, else the node subnets.
  existing_control_plane_subnet_ids = length(var.existing_control_plane_subnet_ids) > 0 ? var.existing_control_plane_subnet_ids : var.existing_node_subnet_ids

  vpc_id                = local.use_existing_vpc ? one(data.aws_vpc.existing[*].id) : one(module.vpc[*].vpc_id)
  vpc_cidr              = local.use_existing_vpc ? one(data.aws_vpc.existing[*].cidr_block) : one(module.vpc[*].vpc_cidr_block)
  node_subnets          = local.use_existing_vpc ? var.existing_node_subnet_ids : one(module.vpc[*].private_subnets)
  control_plane_subnets = local.use_existing_vpc ? local.existing_control_plane_subnet_ids : one(module.vpc[*].private_subnets)

  # Customer-managed KMS key for every EBS volume: node disks and persistent volumes.
  # null = the AWS managed key.
  ebs_kms_key_arn = var.ebs_kms_key_arn != "" ? var.ebs_kms_key_arn : null
}

# --- Option A: new VPC (only when existing_vpc_id is empty) ---
# Private subnets: nodes and internal load balancers.
# Public subnets: only the NAT gateway (outbound internet to pull images).
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.0"
  count   = local.use_existing_vpc ? 0 : 1

  name = "${var.cluster_name}-vpc"
  cidr = var.vpc_cidr

  azs             = local.azs
  private_subnets = [for k, v in local.azs : cidrsubnet(var.vpc_cidr, 4, k)]
  public_subnets  = [for k, v in local.azs : cidrsubnet(var.vpc_cidr, 8, k + 48)]

  enable_nat_gateway   = true
  single_nat_gateway   = true
  enable_dns_hostnames = true

  # Subnet discovery for the AWS Load Balancer Controller
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }
}

# The VPC module became optional (count). This keeps the VPC of a cluster created with an
# earlier version of this folder: without it, the next apply would destroy and recreate it.
moved {
  from = module.vpc
  to   = module.vpc[0]
}

# --- Option B: the customer's VPC and subnets ---
# Only read, to check them before anything is created. The EKS cluster depends on them
# through local.vpc_id, so the checks also run with the first, targeted apply.
data "aws_subnet" "existing" {
  for_each = toset(local.use_existing_vpc ? distinct(concat(var.existing_node_subnet_ids, var.existing_control_plane_subnet_ids)) : [])
  id       = each.value
}

data "aws_vpc" "existing" {
  count = local.use_existing_vpc ? 1 : 0
  id    = var.existing_vpc_id

  lifecycle {
    postcondition {
      condition     = self.enable_dns_support && self.enable_dns_hostnames
      error_message = "existing_vpc_id: the VPC needs DNS resolution and DNS hostnames enabled."
    }
    postcondition {
      condition     = length(var.existing_node_subnet_ids) > 0
      error_message = "existing_node_subnet_ids: give at least one private subnet for the nodes."
    }
    postcondition {
      condition     = alltrue([for s in data.aws_subnet.existing : s.vpc_id == var.existing_vpc_id])
      error_message = "Every subnet in existing_node_subnet_ids and existing_control_plane_subnet_ids must belong to existing_vpc_id."
    }
    postcondition {
      condition     = length(distinct([for id in local.existing_control_plane_subnet_ids : data.aws_subnet.existing[id].availability_zone])) >= 2
      error_message = "The EKS control plane needs subnets in at least 2 Availability Zones. List them in existing_control_plane_subnet_ids."
    }
  }
}

# Option B: the AWS Load Balancer Controller finds the subnets for internal load balancers
# by this tag. It is added to the customer's node subnets, and removed again on destroy.
resource "aws_ec2_tag" "internal_elb" {
  for_each    = toset(local.use_existing_vpc ? var.existing_node_subnet_ids : [])
  resource_id = each.value
  key         = "kubernetes.io/role/internal-elb"
  value       = "1"
}

# --- Customer-managed KMS key (optional, both options) ---
# Auto Scaling launches the nodes with its service-linked role, which needs a grant on the
# key to create the encrypted root disks. Without it the nodes fail with Client.InternalError.
data "aws_caller_identity" "current" {}

resource "aws_kms_grant" "autoscaling" {
  count             = local.ebs_kms_key_arn != null ? 1 : 0
  name              = "${var.cluster_name}-autoscaling-ebs"
  key_id            = local.ebs_kms_key_arn
  grantee_principal = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-service-role/autoscaling.amazonaws.com/AWSServiceRoleForAutoScaling"
  operations        = ["Encrypt", "Decrypt", "ReEncryptFrom", "ReEncryptTo", "GenerateDataKey", "GenerateDataKeyWithoutPlaintext", "DescribeKey", "CreateGrant"]
}

# --- EKS cluster ---
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.0"

  cluster_name    = var.cluster_name
  cluster_version = var.k8s_version

  vpc_id                   = local.vpc_id
  subnet_ids               = local.node_subnets
  control_plane_subnet_ids = local.control_plane_subnets

  # Public API endpoint so terraform/kubectl/CloudShell can reach it.
  # The customer can restrict it later with cluster_endpoint_public_access_cidrs.
  cluster_endpoint_public_access  = true
  cluster_endpoint_private_access = true

  # Whoever runs terraform apply gets cluster-admin (replaces the manual access entry step)
  enable_cluster_creator_admin_permissions = true

  cluster_addons = {
    coredns    = { most_recent = true }
    kube-proxy = { most_recent = true }
    vpc-cni = {
      most_recent    = true
      before_compute = true
      # Option B, small subnets: every pod takes an IP from the node subnet, and by default
      # each node also keeps a whole spare network interface of IPs (about 14). With these
      # settings a node takes IPs as its pods need them: at least 10, and only 2 spare.
      configuration_values = local.use_existing_vpc ? jsonencode({
        env = {
          WARM_IP_TARGET    = "2"
          MINIMUM_IP_TARGET = "10"
        }
      }) : null
    }
    aws-ebs-csi-driver = {
      most_recent              = true
      service_account_role_arn = module.ebs_csi_irsa.iam_role_arn
    }
  }

  eks_managed_node_groups = {
    workers = {
      name           = "${var.cluster_name}-ng"
      instance_types = var.node_instance_types
      ami_type       = "AL2023_x86_64_STANDARD"

      # Default role name "<name>-eks-node-group-" exceeds the 38-char IAM name_prefix limit
      iam_role_name = "${var.cluster_name}-nodes"

      min_size     = var.node_min_size
      max_size     = var.node_max_size
      desired_size = var.node_desired_size

      key_name = var.ec2_key_pair != "" ? var.ec2_key_pair : null

      # false = EKS creates the launch template itself, for accounts where a policy (SCP) denies
      # ec2:CreateLaunchTemplate. Then disk_size applies, and the settings below (gp3, the KMS
      # key and IMDS) do not: the defaults of EKS and of the account apply instead.
      use_custom_launch_template = var.node_custom_launch_template
      disk_size                  = var.node_disk_size

      # IMDSv2 only, with hop limit 2 so that pods can reach it. It is the module default,
      # written here for customers whose security policy requires it.
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 2
      }

      # With the module's launch template "disk_size" is ignored: set the root volume here
      block_device_mappings = {
        xvda = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size = var.node_disk_size
            volume_type = "gp3"
            encrypted   = true
            # Taken from the grant, so that the grant exists before the nodes start
            # (also with the first, targeted apply).
            kms_key_id            = local.ebs_kms_key_arn != null ? aws_kms_grant.autoscaling[0].key_id : null
            delete_on_termination = true
          }
        }
      }
    }
  }
}

# --- IAM roles for service accounts (IRSA) ---
module "ebs_csi_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.0"

  role_name             = "${var.cluster_name}-ebs-csi"
  attach_ebs_csi_policy = true
  # Lets the EBS CSI driver create volumes encrypted with the customer's KMS key
  ebs_csi_kms_cmk_ids = local.ebs_kms_key_arn != null ? [local.ebs_kms_key_arn] : []

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:ebs-csi-controller-sa"]
    }
  }
}

module "lb_controller_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  version = "~> 5.0"

  role_name                              = "${var.cluster_name}-aws-lb-controller"
  attach_load_balancer_controller_policy = true

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-load-balancer-controller"]
    }
  }
}
