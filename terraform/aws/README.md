# OneConnect on AWS: Terraform for the EKS cluster

Creates the AWS infrastructure that the OneConnect charts run on:

| Resource | Details |
|---|---|
| Network | **Option A (default):** a new VPC across 3 availability zones, with private `/20` subnets for the nodes, public `/24` subnets and a single NAT gateway. **Option B:** subnets of a VPC that the customer already has; see [Option B](#option-b-an-existing-vpc-of-the-customer) |
| Cluster | Amazon EKS, with its own KMS key for secrets encryption and a CloudWatch log group. The API endpoint is public and private |
| Nodes | A managed node group: 2 × `m6a.xlarge` by default (up to 4), each with an encrypted 100 GiB `gp3` disk. IMDSv2 is required |
| Add-ons | CoreDNS, kube-proxy, VPC CNI and the EBS CSI driver |
| For the charts | The `gp3` StorageClass and the AWS Load Balancer Controller `3.7.0`, which creates the NLBs for the frontend, the API gateway and AKHQ |

It does not install OneConnect. Once the cluster is ready, follow the [installation guide for AWS](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/AWS/SmartGateway_Helm_Chart_AWS.md) in the OneConnect documentation, which also covers the requirements, the secrets and the first use. The install order is summarized in the [repository README](../../README.md).

## Before you start

- **An IAM identity with administrator permissions.** It must be able to create IAM roles.
  - Whoever runs Terraform becomes the cluster administrator.
  - Use the same identity for `kubectl` and Helm, or add an EKS access entry for the other one.
- **The region, and the network.** There are two options:
  - **Option A (default): a new VPC,** with the range `10.150.0.0/16` unless you set another in `vpc_cidr`. Keep it if it does not overlap the customer's networks; otherwise choose a `/20` or larger that does not. SAP usually reaches OneConnect through a VPN, a peering or a Transit Gateway, and overlapping ranges cannot be routed.
  - **Option B: a VPC that the customer already has**, for when their policy does not allow a new VPC or a range that large. See [Option B](#option-b-an-existing-vpc-of-the-customer).
- **The customer's security policies**, if they have any: their own KMS key for the disks, IMDSv2, or a policy (SCP) that restricts what can be created. See [Security policies of the customer](#security-policies-of-the-customer).
- **A free cluster name.** If a cluster with the same name existed before, its log group `/aws/eks/<cluster_name>/cluster` and its KMS alias `alias/eks/<cluster_name>` must be gone. These two commands must print `[]` (in Git Bash on Windows, `MSYS_NO_PATHCONV=1` keeps the path `/aws/eks/…` as it is):

  ```bash
  MSYS_NO_PATHCONV=1 aws logs describe-log-groups --region <region> --log-group-name-prefix /aws/eks/<cluster_name>/cluster --query 'logGroups[].logGroupName'
  aws kms list-aliases --region <region> --query "Aliases[?AliasName=='alias/eks/<cluster_name>'].AliasName"
  ```

## Variables

Copy `terraform.tfvars.example` to `terraform.tfvars` and edit it. Git ignores `terraform.tfvars`.

| Variable | Default | What it is |
|---|---|---|
| `aws_region` | *(none, on purpose)* | Region. The availability zones are picked from it |
| `cluster_name` | `smartgateway` | Cluster name, also used as the prefix of its resources |
| `customer` | `smartgateway` | Added as the `Customer` tag to every resource |
| `vpc_cidr` | `10.150.0.0/16` | Option A: range of the new VPC |
| `existing_vpc_id` | `""` | Option B: ID of the customer's VPC. Empty means option A |
| `existing_node_subnet_ids` | `[]` | Option B: private subnets for the nodes, the pods and the internal load balancers |
| `existing_control_plane_subnet_ids` | `[]` | Option B: subnets for the EKS control plane, in 2 or more availability zones. Empty means the node subnets |
| `k8s_version` | `1.35` | EKS version. Use one in standard support: older ones bill extended support |
| `node_instance_types` | `["m6a.xlarge"]` | Node instance types |
| `node_desired_size`, `node_min_size`, `node_max_size` | `2`, `2`, `4` | Node count. Keep at least 2 |
| `node_disk_size` | `100` | Disk per node, in GiB |
| `ec2_key_pair` | `""` | Optional EC2 key pair for SSH access to the nodes |
| `ebs_kms_key_arn` | `""` | The customer's KMS key for every EBS volume. Empty means the AWS managed key |
| `node_custom_launch_template` | `true` | `false` only if a policy (SCP) denies `ec2:CreateLaunchTemplate` |

## Option B: an existing VPC of the customer

Use it when the customer's policy does not allow a new VPC or a range as large as `/20`. Terraform creates nothing in their network. It reads the VPC and the subnets, checks them before it creates anything else, and tags the node subnets.

**What the customer provides:**
- **The VPC**, with DNS resolution and DNS hostnames enabled.
- **Subnets for the nodes** (`existing_node_subnet_ids`). They must be private, with a route to a NAT gateway, because the nodes pull images from public registries. Every node, every pod and every internal load balancer takes an IP from them, so size them with the capacity below.
- **Subnets for the control plane** (`existing_control_plane_subnet_ids`), in 2 or more availability zones, with at least 6 free IPs each (AWS recommends 16). A `/28` is enough.
- **Permission to tag the node subnets** with `kubernetes.io/role/internal-elb=1`. The Load Balancer Controller finds the subnets for internal load balancers by that tag.
- **Only for public load balancers:** public subnets tagged `kubernetes.io/role/elb=1`, in the availability zones of the nodes. By default, the charts create internal load balancers.

**Check the VPC before the first apply.** These commands only read. Terraform checks the DNS of the VPC, the node subnets, that every subnet belongs to the VPC and the availability zones of the control plane (see the messages below), but not these points. Set the values of the customer first:

```bash
REGION=<region>
VPC=<vpc-id>
NODES="<node-subnet-id>"   # the node subnets, separated by spaces
KMS=""                     # the ARN of the customer's KMS key, only if they use one
```

1. **The free IPs of the node subnets.** A `/26` has 59 usable IPs, and the cluster alone, without the charts, uses 22. See the capacity below.

   ```bash
   aws ec2 describe-subnets --region $REGION --subnet-ids $NODES \
     --query 'Subnets[].[SubnetId,AvailabilityZone,CidrBlock,AvailableIpAddressCount]' --output table
   ```

2. **The outbound internet access of the node subnets.** Each one must route `0.0.0.0/0` to a NAT gateway (`nat-…`) or to a Transit Gateway (`tgw-…`). An internet gateway (`igw-…`) means a public subnet, which does not work for the nodes.

   ```bash
   for s in $NODES; do
     echo "== $s"
     aws ec2 describe-route-tables --region $REGION --filters Name=association.subnet-id,Values=$s \
       --query "RouteTables[].Routes[?DestinationCidrBlock=='0.0.0.0/0'].[NatGatewayId,TransitGatewayId,GatewayId]" --output text
   done
   ```

   If nothing is printed for a subnet, it uses the main route table of the VPC:

   ```bash
   aws ec2 describe-route-tables --region $REGION --filters Name=vpc-id,Values=$VPC Name=association.main,Values=true \
     --query "RouteTables[].Routes[?DestinationCidrBlock=='0.0.0.0/0'].[NatGatewayId,TransitGatewayId,GatewayId]" --output text
   ```

3. **Whether the node subnets already have the tag** `kubernetes.io/role/internal-elb`, for example because another cluster uses them. If they do, keep the tag when you destroy (see [Destroy](#destroy)).

   ```bash
   aws ec2 describe-tags --region $REGION \
     --filters Name=resource-id,Values=${NODES// /,} Name=key,Values=kubernetes.io/role/internal-elb \
     --query 'Tags[].[ResourceId,Value]' --output text
   ```

4. **Only with a KMS key of the customer:** the key must show `SYMMETRIC_DEFAULT ENCRYPT_DECRYPT Enabled`, and the service-linked role of Auto Scaling must exist (see [Security policies of the customer](#security-policies-of-the-customer)).

   ```bash
   aws kms describe-key --region $REGION --key-id "$KMS" --query 'KeyMetadata.[KeySpec,KeyUsage,KeyState]' --output text
   aws iam get-role --role-name AWSServiceRoleForAutoScaling --query Role.Arn --output text
   ```

**If the VPC or the subnets do not meet the requirements**, the first plan stops before it creates anything, with one of these messages:

| Message | What is missing |
|---|---|
| `existing_vpc_id: the VPC needs DNS resolution and DNS hostnames enabled.` | DNS resolution and DNS hostnames, enabled in the VPC by the customer |
| `existing_node_subnet_ids: give at least one private subnet for the nodes.` | The node subnet, in `terraform.tfvars` |
| `Every subnet in existing_node_subnet_ids and existing_control_plane_subnet_ids must belong to existing_vpc_id.` | A subnet of another VPC is listed: check the IDs |
| `The EKS control plane needs subnets in at least 2 Availability Zones. List them in existing_control_plane_subnet_ids.` | One more control plane subnet, in another availability zone |

**What changes compared with option A:**
- **The VPC CNI takes IPs as the pods need them** (`WARM_IP_TARGET=2`, `MINIMUM_IP_TARGET=10`). Each node starts with 11 IPs, its own and 10 for pods, and keeps 2 spare. With the defaults, which option A keeps, each node also holds a whole spare network interface (14 IPs on an `m6a.xlarge`).
- **The nodes run only in the availability zones of the node subnets.** With a single subnet, OneConnect depends on that one zone.

**Capacity of a `/26`** (59 usable IPs), from a test with 2 × `m6a.xlarge` nodes and Kafka in the cluster. Every load balancer is counted as internal, with 1 IP each:

| What is running | IPs in use | Free |
|---|---|---|
| The cluster, without the charts | 22 | 37 |
| OneConnect and `kafka-platform` | 33 | 26 |
| OneConnect with 1 workspace | 40 | 19 |

- **Each workspace takes 7 IPs:** its 6 pods (3 producers and 3 consumers) and the load balancer of its producer.
- **A new load balancer needs at least 8 free IPs in its subnet.** AWS requires it when it picks the address, as it does for these load balancers. So in a `/26`, plan for 2 workspaces; a third one may not get its load balancer. For more, ask for a `/25` or a larger node subnet.
- **Updates need free IPs too.** A rolling update starts each new pod before it stops the old one. An update of the nodes, for a new Kubernetes version or AMI, starts up to 2 new nodes per availability zone before it removes the old ones, and each new node takes 11 IPs.
- **When the subnet runs out of IPs**, new pods stay in `ContainerCreating`, with the event `failed to assign an IP address to container`.

## Security policies of the customer

These settings work with both network options.

- **A KMS key of the customer for the disks** (`ebs_kms_key_arn`). It encrypts the disks of the nodes and the persistent volumes of Kafka and of the database. Without it, AWS uses its managed key.
  - It must be a symmetric key in the region of the cluster.
  - Terraform gives the Auto Scaling service-linked role a grant on the key, which it needs to start the nodes with encrypted disks. The role of the EBS CSI driver also gets permission to use the key.
  - With the default key policy, nothing else is needed. If the customer's key policy does not let IAM policies give access to the key, it must name the identity that runs Terraform and the role `<cluster_name>-ebs-csi`.
  - The service-linked role `AWSServiceRoleForAutoScaling` must exist in the account. AWS creates it the first time Auto Scaling is used. In a new account, create it before the first apply:

    ```bash
    aws iam create-service-linked-role --aws-service-name autoscaling.amazonaws.com
    ```

  - If the key is disabled or deleted, the nodes cannot start and the volumes cannot be read. The customer must keep it enabled while OneConnect runs.
- **IMDSv2.** The nodes always require it (`http_tokens = required`), with a hop limit of 2 so that the pods can reach the instance metadata. It needs no variable.
- **A policy (SCP) that denies `ec2:CreateLaunchTemplate`.** Set `node_custom_launch_template = false`, and EKS creates the launch template of the nodes itself.
  - The settings of this folder for the node disks (`gp3` and the customer's KMS key) and for IMDS then do not apply; the defaults of EKS and of the account do.
  - If the customer also wants their key on the node disks, they can turn on EBS encryption by default in the account, with that key.
  - **Decide it before the first apply:** changing it later replaces the node group.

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

4. **First apply:** the network, the cluster, the nodes and the IAM roles. It takes about 15 minutes, and it plans about 68 resources with option A or 45 with option B, plus 1 with `ebs_kms_key_arn`. With option B, `-target=module.vpc` finds nothing to create, and that is expected. Paste this line alone: the `yes` prompt would read the next line.

   ```bash
   terraform apply -target=module.vpc -target=module.eks -target=module.ebs_csi_irsa -target=module.lb_controller_irsa
   ```

5. **Second apply:** the `gp3` StorageClass and the Load Balancer Controller, 2 resources. With option B, it also tags each node subnet. It runs separately because it needs the cluster to exist.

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
git clone https://github.com/Onibex/oneconnect-deployment.git
cd oneconnect-deployment/terraform/aws
cp terraform.tfvars.example terraform.tfvars    # then edit it
terraform init
terraform apply -target=module.vpc -target=module.eks -target=module.ebs_csi_irsa -target=module.lb_controller_irsa
terraform apply
$(terraform output -raw configure_kubectl)
```

The state stays in this folder as `terraform.tfstate`. Git ignores it, so keep a backup.

## Destroy

1. **Uninstall the charts, and delete the load balancers and the volumes.** Kubernetes creates load balancers and EBS volumes that Terraform does not know about. If they remain, they keep billing, and with option A the VPC cannot be deleted.

   ```bash
   helm uninstall oneconnect -n oneconnect --wait --timeout 10m
   helm uninstall kafka-platform -n kafka --wait --timeout 10m
   helm uninstall strimzi-operator -n kafka --wait --timeout 5m
   kubectl delete svc -A --field-selector spec.type=LoadBalancer --wait=true
   kubectl delete ns oneconnect kafka datasynchub --ignore-not-found --wait=true
   kubectl get pv    # must be empty
   ```

   `helm uninstall oneconnect` leaves two things behind, and the two `kubectl delete` commands remove them:
   - the load balancers that the builder creates for each workspace: the one of its producer, and those of its Ask SAP and SAP OTel Bridge, if they exist;
   - the `datasynchub` namespace, which the chart keeps on purpose.

2. **Check the VPC endpoints.** Amazon GuardDuty can add one on its own, and it also blocks the deletion of the VPC. This command must print `[]`. With option B, skip this step: Terraform does not delete the customer's VPC.

   ```bash
   aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=$(terraform output -raw vpc_id) --query 'VpcEndpoints[].ServiceName'
   ```

3. **Destroy**, from the folder that holds the state. It takes 12 to 15 minutes, and it plans about 70 resources with option A or 48 with option B, plus 1 with `ebs_kms_key_arn`.

   ```bash
   terraform destroy
   ```

The KMS key of the cluster stays in `PendingDeletion` for 30 days, at no cost. The log group and the KMS alias are deleted, so a new cluster can reuse the name.

With option B:
- The destroy also removes the `kubernetes.io/role/internal-elb` tag from the node subnets. If they had it before OneConnect, for example because another cluster uses them, keep it by running `terraform state rm aws_ec2_tag.internal_elb` before the destroy.
- The customer's KMS key (`ebs_kms_key_arn`) is not deleted; only its grant is removed.

## Notes

- **Versions:**
  - the providers are locked in `.terraform.lock.hcl`: AWS `5.100.0`, Helm `2.17.0` and Kubernetes `2.38.0`;
  - the modules follow `~>` ranges;
  - the Load Balancer Controller chart is pinned to `3.7.0`.
- **The EKS API endpoint is public**, and it always requires IAM authentication. Restrict it with `cluster_endpoint_public_access_cidrs` in `main.tf` when the customer's network allows it.
- **The state is local.** A remote backend, such as S3, is not configured yet.
- **A cluster created with an earlier version of this folder** keeps its VPC. Run `terraform init` and `terraform plan`: the plan moves the VPC resources to `module.vpc[0]` and has nothing to add, change or destroy. Apply it to record the move in the state.
- **Tested** with EKS 1.35, creating the cluster both from CloudShell and from a workstation. The OneConnect charts 1.1.1 were tested on 2026-12-11 on a cluster created with this Terraform from a workstation, from the installation to the destroy. Data sent from SAP was tested with the charts 1.1.0, which use the same images.
  - **Option B** was tested from a workstation, in a VPC set up like a customer's: a `/26` subnet for the nodes and three `/28` subnets for the control plane, with a customer KMS key. The test covered the charts and data sent from SAP.
  - **The update** from the previous version was tested on an option A cluster.
