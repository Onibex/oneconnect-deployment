# OneConnect on AWS: Terraform for the EKS cluster

Creates the AWS infrastructure that the OneConnect charts run on:

| Resource | Details |
|---|---|
| Network | A VPC across 3 availability zones: private `/20` subnets for the nodes, public `/24` subnets and a single NAT gateway |
| Cluster | Amazon EKS, with its own KMS key for secrets encryption and a CloudWatch log group. The API endpoint is public and private |
| Nodes | A managed node group: 2 × `m6a.xlarge` by default (up to 4), each with a 100 GiB disk |
| Add-ons | CoreDNS, kube-proxy, VPC CNI and the EBS CSI driver |
| For the charts | The `gp3` StorageClass and the AWS Load Balancer Controller `3.7.0`, which creates the NLBs for the frontend, the API gateway and AKHQ |

It does not install OneConnect. Once the cluster is ready, follow the install order in the [repository README](../../README.md).

## Before you start

- **An IAM identity with administrator permissions.** It must be able to create IAM roles.
  - Whoever runs Terraform becomes the cluster administrator.
  - Use the same identity for `kubectl` and Helm, or add an EKS access entry for the other one.
- **The region**, and **a VPC CIDR** (`/20` or larger) that does not overlap the customer's networks. SAP usually reaches OneConnect through a VPN, a peering or a Transit Gateway, and overlapping ranges cannot be routed.
- **A free cluster name.** If a cluster with the same name existed before, its log group `/aws/eks/<cluster_name>/cluster` and its KMS alias must be gone.

## Variables

Copy `terraform.tfvars.example` to `terraform.tfvars` and edit it. Git ignores `terraform.tfvars`.

| Variable | Default | What it is |
|---|---|---|
| `aws_region` | *(none, on purpose)* | Region. The availability zones are picked from it |
| `cluster_name` | `smartgateway` | Cluster name, also used as the prefix of its resources |
| `customer` | `smartgateway` | Added as the `Customer` tag to every resource |
| `vpc_cidr` | `10.150.0.0/16` | VPC range |
| `k8s_version` | `1.35` | EKS version. Use one in standard support: older ones bill extended support |
| `node_instance_types` | `["m6a.xlarge"]` | Node instance types |
| `node_desired_size`, `node_min_size`, `node_max_size` | `2`, `2`, `4` | Node count. Keep at least 2 |
| `node_disk_size` | `100` | Disk per node, in GiB |
| `ec2_key_pair` | `""` | Optional EC2 key pair for SSH access to the nodes |

## Create the cluster from AWS CloudShell

CloudShell already has the AWS CLI and `kubectl`, and it runs as the console user. Open it in the region of the deployment and always use that same region, because the CloudShell home directory, where the state is kept, is per region.

1. **Upload the files.** Build a zip of this folder from a clone of the repository. `core.autocrlf=false` keeps the LF line endings when you build it on Windows.

   ```bash
   git -c core.autocrlf=false archive --format=zip -o oneconnect-terraform-aws.zip HEAD:terraform/aws
   ```

   Upload it with **Actions → Upload file**, and unzip it in CloudShell:

   ```bash
   mkdir -p ~/terraform && cd ~/terraform && unzip ~/oneconnect-terraform-aws.zip
   ```

2. **Create `terraform.tfvars`:**

   ```bash
   cp terraform.tfvars.example terraform.tfvars && nano terraform.tfvars
   ```

3. **Install Terraform and initialize the folder, in a single line.** If you paste these commands as several lines, `sudo dnf` swallows the lines that follow it.

   ```bash
   cd ~/terraform && sudo dnf install -y dnf-plugins-core && sudo dnf config-manager --add-repo https://rpm.releases.hashicorp.com/AmazonLinux/hashicorp.repo && sudo dnf install -y terraform && export TF_DATA_DIR=/tmp/tfdata && terraform init
   ```

   `TF_DATA_DIR` keeps the providers in `/tmp`, because the CloudShell home directory has only 1 GB.

4. **First apply:** the network, the cluster, the nodes and the IAM roles. It plans about 68 resources and takes about 15 minutes. Paste this line alone: the `yes` prompt would read the next line.

   ```bash
   terraform apply -target=module.vpc -target=module.eks -target=module.ebs_csi_irsa -target=module.lb_controller_irsa
   ```

5. **Second apply:** the `gp3` StorageClass and the Load Balancer Controller, 2 resources. It runs separately because it needs the cluster to exist.

   ```bash
   terraform apply
   ```

6. **Check** that 2 nodes are `Ready` and that the StorageClass exists. Use the `aws_region` and the `cluster_name` of your `terraform.tfvars`. This step does not need Terraform, so it also works after CloudShell restarts:

   ```bash
   aws eks update-kubeconfig --region <aws_region> --name <cluster_name> && kubectl get nodes && kubectl get storageclass gp3
   ```

7. **Download the state** with **Actions → Download file** (`terraform/terraform.tfstate`) and keep it somewhere safe. Without it, the infrastructure cannot be changed or destroyed with Terraform.

CloudShell ends the session after about 20 minutes without keyboard or mouse activity. Touch the tab every few minutes while an apply runs. When you open it again, only the home directory is kept, with the state: Terraform is gone (`terraform: command not found`), and so is `/tmp/tfdata`.
- **Before any `terraform` command in a new session**, repeat step 3. Checking the cluster (step 6) and downloading the state (step 7) do not need it.
- **If it closes between the two applies:** repeat step 3 and run the missing apply.
- **If it closes during an apply:** check what was created before you run the apply again.

## Create the cluster from a workstation

You need Terraform 1.5 or later, the AWS CLI, and credentials for the identity that will administer the cluster.

```bash
cd terraform/aws
cp terraform.tfvars.example terraform.tfvars    # then edit it
terraform init
terraform apply -target=module.vpc -target=module.eks -target=module.ebs_csi_irsa -target=module.lb_controller_irsa
terraform apply
$(terraform output -raw configure_kubectl)
```

The state stays in this folder as `terraform.tfstate`. Git ignores it, so keep a backup.

## Destroy

1. **Uninstall the charts, and delete the load balancers and the volumes.** Kubernetes creates load balancers and EBS volumes that Terraform does not know about. If they remain, the VPC cannot be deleted and the volumes keep billing.

   ```bash
   helm uninstall oneconnect -n oneconnect --wait --timeout 10m
   helm uninstall kafka-platform -n kafka --wait --timeout 10m
   helm uninstall strimzi-operator -n kafka --wait --timeout 5m
   kubectl delete svc -A --field-selector spec.type=LoadBalancer --wait=true
   kubectl delete ns oneconnect kafka datasynchub --ignore-not-found --wait=true
   kubectl get pv    # must be empty
   ```

   `helm uninstall oneconnect` leaves two things behind, and the two `kubectl delete` commands remove them:
   - the load balancer that the builder creates for the producer of each workspace;
   - the `datasynchub` namespace, which the chart keeps on purpose.

2. **Check the VPC endpoints.** Amazon GuardDuty can add one on its own, and it also blocks the deletion of the VPC. This command must print `[]`:

   ```bash
   aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=$(terraform output -raw vpc_id) --query 'VpcEndpoints[].ServiceName'
   ```

3. **Destroy**, from the folder that holds the state. It plans about 70 resources and takes 12 to 15 minutes.

   ```bash
   terraform destroy
   ```

The KMS key stays in `PendingDeletion` for 30 days, at no cost. The log group and the KMS alias are deleted, so a new cluster can reuse the name.

## Notes

- **Versions:**
  - the providers are locked in `.terraform.lock.hcl`: AWS `5.100.0`, Helm `2.17.0` and Kubernetes `2.38.0`;
  - the modules follow `~>` ranges;
  - the Load Balancer Controller chart is pinned to `3.7.0`.
- **The EKS API endpoint is public**, and it always requires IAM authentication. Restrict it with `cluster_endpoint_public_access_cidrs` in `main.tf` when the customer's network allows it.
- **The state is local.** A remote backend, such as S3, is not configured yet.
- **Tested** with EKS 1.35, creating the cluster both from CloudShell and from a workstation. The OneConnect charts 1.1.0 were tested end to end on a cluster created with this Terraform.
