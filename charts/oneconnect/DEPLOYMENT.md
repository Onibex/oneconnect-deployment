# SmartGateway Helm Chart — Quick Deployment Guide (Multi-Cloud)

This Helm Chart deploys SmartGateway on Kubernetes (microservices + MariaDB database + required configuration).

> Run every command from the root of the `oneconnect-deployment` repository: the charts are in `charts/oneconnect` and `charts/kafka-platform`.

## Multi-Cloud Support

Optimized for:
- EKS (AWS)
- AKS (Azure)
- GKE (GCP)

---

## Before You Start (Requirements)

You need:

- Compressed folder: `SmartGatewayHelmChart.zip`
- Kubernetes 1.19+
- Helm 3.0+
- Cluster access (`kubectl` configured)
- Docker Hub token (provided by the Onibex Team)
- PersistentVolume provisioner (database and DataSyncHub)
- Cloud-specific controllers/CSI drivers (LoadBalancer + Storage)

Verify tooling:

```bash
kubectl version --client
helm version
kubectl get nodes
```

---

## 1. Connect to Your Cluster

### AWS (EKS)

Go to your EKS resources and connect to CloudShell. Then verify your identity:

```bash
aws sts get-caller-identity
```

List your EKS clusters:

```bash
aws eks list-clusters --region us-east-2
```

Configure kubectl access (replace `CLUSTER_NAME` and region as needed):

```bash
aws eks update-kubeconfig --region us-east-2 --name CLUSTER_NAME
```

---

## 1.2 Prepare the Chart

Upload the ZIP file to CloudShell and extract it:

```bash
unzip SmartGatewayHelmChart.zip
cd kafka-aws-test   # folder where Chart.yaml exists
```

---

## 2. Install Strimzi Operator

Strimzi is the Kubernetes operator that manages Kafka clusters declaratively. It must be installed and running before any Kafka resources are applied.

### Step 2.1 — Install via Helm

```bash
helm install strimzi-operator strimzi-kafka-operator \
  --repo https://strimzi.io/charts/ \
  --version 0.51.0 \
  --namespace kafka \
  --create-namespace
```

### Step 2.2 — Verify Operator Health

```bash
kubectl get pods -n kafka | grep strimzi-cluster-operator
```

Expected result:
```
strimzi-cluster-operator-xxxx   1/1   Running
```

> **Important:** Do not proceed to Step 3 until the `strimzi-cluster-operator` pod shows `1/1 Running`.

---

## 3. Deploy Kafka Stack

Deploys: Kafka 4.2 (KRaft mode), Confluent Schema Registry 7.6.0, and AKHQ (Kafka UI).

> **Note:** Deployment order matters. Always follow the phases below in sequence.

### Phase 1 — Deploy the Kafka Cluster

Choose the command for your cloud. The `--set loadBalancer.type` flag controls whether AKHQ is accessible internally (within the VPC/VNet) or externally (from the internet).

**AWS (EKS)**
```bash
helm install kafka-platform charts/kafka-platform \
  --namespace kafka \
  --values charts/kafka-platform/values.yaml \
  --values charts/kafka-platform/values-aws.yaml \
  --values charts/kafka-platform/secrets.local.yaml \
  --set loadBalancer.type=external
```

**Azure (AKS)**
```bash
helm install kafka-platform charts/kafka-platform \
  --namespace kafka \
  --values charts/kafka-platform/values.yaml \
  --values charts/kafka-platform/values-azure.yaml \
  --values charts/kafka-platform/secrets.local.yaml \
  --set loadBalancer.type=external
```

**GCP (GKE)**
```bash
helm install kafka-platform charts/kafka-platform \
  --namespace kafka \
  --values charts/kafka-platform/values.yaml \
  --values charts/kafka-platform/values-gcp.yaml \
  --values charts/kafka-platform/secrets.local.yaml \
  --set loadBalancer.type=external
```

### Phase 2 — Wait for Kafka Pods

```bash
kubectl get pods -n kafka -w
```

All pods must show `1/1 Running` before proceeding:

```
kafka-cluster-main-pool-0          1/1   Running
kafka-cluster-entity-operator-xxx  1/1   Running
schema-registry-xxx                1/1   Running
akhq-xxx                           1/1   Running
```

---

## Secrets (required)

No credentials are stored in this repository. Before installing, create these files **outside git**
(both names are in `.gitignore`) and generate fresh values with `openssl rand -hex 32`:

`charts/oneconnect/secrets.local.yaml` (OneConnect chart):
```yaml
database:
  rootPassword: "<random>"
  password: "<random>"
appSecrets:
  jwtSecret: "<random, 64 hex chars>"
  softToken: "<random>"
  emailPassword: "<SMTP API key>"
```

`charts/kafka-platform/secrets.local.yaml` (AKHQ):
```yaml
akhq:
  security:
    jwtSecret: "<random, min 32 chars>"
    users:
      - username: admin
        password: "<sha256 of the admin password>"   # echo -n 'pwd' | sha256sum
        groups: [admin]
```

Alternatively, create the Secrets yourself (e.g. synced from AWS Secrets Manager with External Secrets)
and set `database.existingSecret` / `appSecrets.existingSecret`. The chart refuses to render if a required
secret is missing.

## 4. Install OneConnect (choose your cloud)

> The `datasynchub` namespace is created automatically.

Replace `[Docker-token]` with your Docker Hub personal access token (e.g. `dckr_pat_xxxxxxxxxxxx`).

**AWS (EKS)**
```bash
helm install oneconnect charts/oneconnect \
  --namespace oneconnect --create-namespace \
  --values charts/oneconnect/values-aws.yaml \
  --values charts/oneconnect/secrets.local.yaml \
  --set dockerHub.token=[Docker-token] \
  --set networking.loadBalancer.type=external \
  --timeout 15m
```

**Azure (AKS)**
```bash
helm install oneconnect charts/oneconnect \
  --namespace oneconnect --create-namespace \
  --values charts/oneconnect/values-azure.yaml \
  --values charts/oneconnect/secrets.local.yaml \
  --set dockerHub.token=[Docker-token] \
  --set networking.loadBalancer.type=external \
  --timeout 15m
```

**GCP (GKE)**
```bash
helm install oneconnect charts/oneconnect \
  --namespace oneconnect --create-namespace \
  --values charts/oneconnect/values-gcp.yaml \
  --values charts/oneconnect/secrets.local.yaml \
  --set dockerHub.token=[Docker-token] \
  --set networking.loadBalancer.type=external \
  --timeout 15m
```

---

## 5. Verify the Deployment

### Check pod status

```bash
kubectl get pods -n oneconnect
```

```bash
# Watch for real-time updates
kubectl get pods -n oneconnect -w
```

### Check services and get external IP

```bash
kubectl get svc -n oneconnect
```

Look for the `internal-frontend` service and note the `EXTERNAL-IP`.

### Access the platform

Once you have the external IP, open it in your browser on port `5050`:

```
http://<EXTERNAL-IP>:5050
```

Example:
```
http://a33bd3f701d5e442abc9828d940699d7-289592184.us-east-2.elb.amazonaws.com:5050
```

---

## Upgrade

To update an existing deployment:

```bash
# AWS
helm upgrade oneconnect charts/oneconnect \
  --namespace oneconnect \
  --values charts/oneconnect/values-aws.yaml \
  --values charts/oneconnect/secrets.local.yaml \
  --set dockerHub.token=[Docker-token]
```

---

## Uninstall

```bash
helm uninstall oneconnect --namespace oneconnect
helm uninstall kafka-platform --namespace kafka
helm uninstall strimzi-operator --namespace kafka
```

To also delete the namespaces:

```bash
kubectl delete namespace oneconnect
kubectl delete namespace kafka
kubectl delete namespace datasynchub
```
