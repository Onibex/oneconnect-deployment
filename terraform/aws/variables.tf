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

# The customer will connect this VPC to their network later (VPN / TGW / peering):
# the range must not overlap with theirs. 10.0.0.0/16 is avoided on purpose.
variable "vpc_cidr" {
  type        = string
  description = "VPC CIDR block (/16). Confirm with the customer that it does not overlap their networks."
  default     = "10.150.0.0/16"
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
