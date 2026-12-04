# Region: confirm with the customer. No default on purpose.
variable "aws_region" {
  type        = string
  description = "AWS region where the cluster is created (e.g. us-east-1, sa-east-1)."
}

variable "customer" {
  type        = string
  description = "Customer name, used for tags."
  default     = "smartgateway"
}

variable "cluster_name" {
  type        = string
  description = "EKS cluster name."
  default     = "smartgateway"
}

# Use a version in EKS standard support (older ones bill extended support).
# Check: aws eks describe-cluster-versions --region <region> --query "clusterVersions[?status=='STANDARD_SUPPORT'].clusterVersion"
variable "k8s_version" {
  type        = string
  description = "Kubernetes version for the EKS cluster."
  default     = "1.35"
}

# Option A. The customer will connect this VPC to their network later (VPN / TGW / peering):
# the range must not overlap with theirs. 10.0.0.0/16 is avoided on purpose.
variable "vpc_cidr" {
  type        = string
  description = "Option A: CIDR block of the new VPC (/20 or larger). Confirm with the customer that it does not overlap their networks. Not used with existing_vpc_id."
  default     = "10.150.0.0/16"
}

# --- Option B: install in an existing VPC of the customer (optional) ---
# Leave existing_vpc_id empty to create a new VPC (option A).
variable "existing_vpc_id" {
  type        = string
  description = "Option B: ID of an existing VPC, with DNS resolution and DNS hostnames enabled. When it is set, vpc_cidr is not used."
  default     = ""
}

variable "existing_node_subnet_ids" {
  type        = list(string)
  description = "Option B: private subnets for the nodes, the pods and the internal load balancers. They need outbound internet access (a NAT route) to pull images. Every pod takes an IP from them."
  default     = []
}

variable "existing_control_plane_subnet_ids" {
  type        = list(string)
  description = "Option B: subnets for the EKS control plane, in at least 2 Availability Zones; it uses a few IPs in each. Empty = the node subnets."
  default     = []
}

# --- Security policies of the customer (optional, both options) ---
variable "ebs_kms_key_arn" {
  type        = string
  description = "ARN of a customer-managed KMS key to encrypt every EBS volume: the node disks and the persistent volumes. Empty = the AWS managed key."
  default     = ""
}

# Set it to false when a policy (SCP) denies ec2:CreateLaunchTemplate.
variable "node_custom_launch_template" {
  type        = bool
  description = "Create a launch template for the nodes (gp3 encrypted root disk, KMS key, IMDSv2). false = EKS uses its own default launch template."
  default     = true
}

# Sizing: Minimum_Requirements.md (POC) = 2 x m6a.xlarge (4 vCPU / 16 GB)
variable "node_instance_types" {
  type        = list(string)
  description = "Instance types for the worker node group."
  default     = ["m6a.xlarge"]
}

variable "node_desired_size" {
  type    = number
  default = 2
}

variable "node_min_size" {
  type    = number
  default = 2
}

variable "node_max_size" {
  type    = number
  default = 4
}

# Root disk per node. 20 GB filled up in a previous deployment and took Kafka down.
variable "node_disk_size" {
  type        = number
  description = "Root EBS volume size (GB) for each worker node."
  default     = 100
}

# Optional SSH key pair for the nodes. Empty = no SSH key (not needed for normal operation).
variable "ec2_key_pair" {
  type        = string
  description = "Existing EC2 key pair name for the nodes (optional)."
  default     = ""
}
