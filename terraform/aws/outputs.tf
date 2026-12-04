output "cluster_name" {
  description = "Name of the EKS cluster."
  value       = module.eks.cluster_name
}

output "cluster_version" {
  description = "Kubernetes version of the cluster."
  value       = module.eks.cluster_version
}

output "region" {
  description = "AWS region where the cluster was deployed."
  value       = var.aws_region
}

output "vpc_id" {
  description = "VPC ID: the new one (option A, for the customer's later VPN / TGW / peering setup) or the customer's (option B)."
  value       = local.vpc_id
}

output "vpc_cidr" {
  description = "VPC CIDR block."
  value       = local.vpc_cidr
}

output "private_subnets" {
  description = "Subnet IDs of the nodes and the internal load balancers."
  value       = local.node_subnets
}

output "configure_kubectl" {
  description = "Command to configure kubectl for this cluster."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}
