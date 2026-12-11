# OneConnect Helm Chart

This Helm Chart deploys the OneConnect platform on Kubernetes, including all microservices, the MariaDB database, and necessary configurations.

## Multi-Cloud Support

This chart is optimized to work on **GCP (GKE)**, **Azure (AKS)**, and **AWS (EKS)**.



## Prerequisites

- Kubernetes 1.19+
- Helm 3.0+
- Outbound access from the nodes to Docker Hub. The images are public: no account or token is needed
- PersistentVolume provisioner (for the database and DataSyncHub)
- **Cloud-specific:** Load Balancer Controller and CSI drivers according to cloud provider

## Deployed Components

- **API Gateway**: Entry gateway for all services
- **Auth Service**: Authentication and authorization service
- **Builder Service**: Dynamic workspace builder
- **CWC Backend**: CWC backend
- **DataSyncHub**: Data synchronization hub
- **Email Builder**: Email builder
- **Frontend**: Web user interface
- **Logs Service**: Log management service
- **Metrics Service**: Metrics service
- **OpenTelemetry Collector**: Telemetry collector
- **Database**: MariaDB 12.3 LTS relational database (StatefulSet `database`)

## Quick Installation

### Secrets (required)

No credentials are stored in this repository. Put them in a `secrets.local.yaml` kept outside git
(`database.rootPassword`, `database.password`, `appSecrets.jwtSecret`, `appSecrets.softToken`,
`appSecrets.emailPassword`, `defaultAccounts.adminPassword`, `defaultAccounts.defaultUserPassword`) or point `database.existingSecret` / `appSecrets.existingSecret` to Secrets
you manage (e.g. AWS Secrets Manager + External Secrets). See DEPLOYMENT.md for the full template.

### Installation by Cloud Provider (Standalone Files)

> Run every command from the root of the `oneconnect-deployment` repository: the charts are in `charts/oneconnect` and `charts/kafka-platform`.

Each `values-{cloud}.yaml` file contains all necessary configuration. The `datasynchub` namespace is created automatically.

#### Google Cloud Platform (GKE)
```bash
helm install oneconnect charts/oneconnect \
  --namespace oneconnect \
  --create-namespace \
  --values charts/oneconnect/values-gcp.yaml \
  --values charts/oneconnect/secrets.local.yaml \
  --timeout 20m
```

#### Microsoft Azure (AKS)
```bash
helm install oneconnect charts/oneconnect \
  --namespace oneconnect \
  --create-namespace \
  --values charts/oneconnect/values-azure.yaml \
  --values charts/oneconnect/secrets.local.yaml \
  --timeout 20m
```

#### Amazon Web Services (EKS)
```bash
helm install oneconnect charts/oneconnect \
  --namespace oneconnect \
  --create-namespace \
  --values charts/oneconnect/values-aws.yaml \
  --values charts/oneconnect/secrets.local.yaml \
  --timeout 20m
```

Use `--timeout 20m`: the services take about 5 minutes to become ready, and then a post-install job connects the frontend to the API gateway. With Helm's default of 5 minutes, that job fails.




### Basic Configuration

The most important settings in `values.yaml`:

```yaml
# Docker Hub: the images are public, so no credentials are needed.
# Only to pull with your own Docker Hub account:
dockerHub:
  createSecret: false  # true creates docker-hub-credentials in oneconnect, datasynchub and kafka
  username: ""         # required with createSecret: true
  token: ""            # required with createSecret: true (in secrets.local.yaml)

# Database (MariaDB) configuration
database:
  rootPassword: ""  # REQUIRED: set in secrets.local.yaml (never commit)
  password: ""      # REQUIRED: set in secrets.local.yaml (never commit)
  user: "adduser"

# Networking
networking:
  ingress:
    enabled: false  # Change to true to use Ingress
  loadBalancer:
    enabled: true   # Internal LoadBalancer by default
```

### Image Configuration

You can change image versions:

```yaml
images:
  apigateway:
    tag: "v1.0.6"
  auth:
    tag: "v1.0.7"
  # ... etc
```

### Default accounts of the console

The database image creates two accounts with a default password that is the same in every
installation: the administrator, `administrator@oneconnect.com`, and the default user,
`poc@onibex.com`. The console cannot change their passwords, so a post-install/post-upgrade Job
sets the ones in `defaultAccounts` (required, also with `appSecrets.existingSecret`). Helm hashes
them with bcrypt: the Secret `oneconnect-default-accounts` keeps only the hashes. To change a
password, change the value and run `helm upgrade`. Installations made with a chart before 1.1.1
keep the default password until their next `helm upgrade` with these values.

```yaml
defaultAccounts:
  adminPassword: ""        # 12 to 64 characters: uppercase, lowercase, number and special character
  defaultUserPassword: ""
```

### Default Local Kafka connection

By default the chart creates a Kafka connection called "Default Local Kafka" for the company
`poc@onibex.com`, pointing to the Kafka of the cluster (`kafka-platform`, no security). It creates the
row in `prd_builder.kafka_secret` (post-install/post-upgrade Job) and the Secret
`poc-onibex.com-default-local-kafka`, which builder needs to start the workspace pods.

```yaml
defaultLocalKafka:
  enabled: true   # false: neither the row nor the Secret is created
  bootstrapAddress: "kafka-cluster-kafka-bootstrap.kafka:9092"
  schemaRegistryUrl: "http://schema-registry.kafka:8081"
```

If the connection is deleted or edited in the UI, the next `helm upgrade` creates it again and puts back
these values. Setting `enabled: false` on an existing installation removes the Secret but not the row.

Two more limits:

- **The builder deletes it together with the last workspace that uses it.** When the last workspace of a
  Kafka connection is deleted, the builder deletes the connection: its row and its Secret. This connection
  is no exception, and it is back with the next `helm upgrade`.
- **A Secret with the same name created outside Helm blocks the upgrade.** If
  `poc-onibex.com-default-local-kafka` already exists without Helm's ownership metadata, for example because
  the builder created it from a connection saved in the UI, `helm upgrade` fails with
  `invalid ownership metadata`. Delete that Secret before the upgrade, or let the release adopt it: label it
  `app.kubernetes.io/managed-by=Helm` and annotate it with `meta.helm.sh/release-name=<release>` and
  `meta.helm.sh/release-namespace=<namespace of the release>`.

### Resource Configuration

Adjust resources for each service:

```yaml
services:
  apigateway:
    resources:
      requests:
        memory: "300Mi"
        cpu: "50m"
      limits:
        memory: "800Mi"
        cpu: "100m"
```

### Advanced Scheduling

#### Tolerations

```yaml
scheduling:
  tolerations:
    - key: "node-type"
      operator: "Equal"
      value: "compute"
      effect: "NoSchedule"
```

#### Node Affinity

```yaml
scheduling:
  nodeAffinity:
    enabled: true
    rules:
      requiredDuringSchedulingIgnoredDuringExecution:
        nodeSelectorTerms:
        - matchExpressions:
          - key: "node-type"
            operator: "In"
            values: ["compute"]
```

#### Pod Anti-Affinity

```yaml
scheduling:
  podAntiAffinity:
    enabled: true
    rules:
      preferredDuringSchedulingIgnoredDuringExecution:
      - weight: 100
        podAffinityTerm:
          labelSelector:
            matchExpressions:
            - key: "app"
              operator: "In"
              values: ["apigateway"]
          topologyKey: "kubernetes.io/hostname"
```

### Networking

#### Using Ingress

> ⚠️ With the charts 1.1.x, SAP Links do not work with the Ingress: the builder no longer creates their load balancers. See [Known Limitations](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/Known_Limitations.md#access-and-network).

```yaml
networking:
  ingress:
    enabled: true
    className: istio
    hosts:
      - host: apigateway.example.com
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: apigateway
                port: 9000
    tls:
      - secretName: tls-cert
        hosts:
          - apigateway.example.com
```

#### Using LoadBalancer

```yaml
networking:
  loadBalancer:
    enabled: true
    type: internal
    annotations:
      networking.gke.io/load-balancer-type: "Internal"
```

## Upgrade

```bash
helm upgrade oneconnect charts/oneconnect \
  --namespace oneconnect \
  --values my-values.yaml \
  --values charts/oneconnect/secrets.local.yaml
```

## Uninstallation

> ⚠️ `helm uninstall` leaves the load balancers that the builder creates for each SAP Link, and they keep billing. To remove everything, follow the Uninstall section of the [AWS](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/AWS/SmartGateway_Helm_Chart_AWS.md#uninstall) or [Azure](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/Azure/SmartGateway_Helm_Chart_Azure.md#uninstall) installation guide.

```bash
helm uninstall oneconnect --namespace oneconnect
```

To also delete the namespace:

```bash
kubectl delete namespace oneconnect
kubectl delete namespace datasynchub
```

## Deployment Verification

### View pod status

```bash
kubectl get pods -n oneconnect
```

### View services

```bash
kubectl get svc -n oneconnect
```

### View namespace events

```bash
kubectl get events -n oneconnect 
```

## Support

For issues or questions, contact the OneConnect team.

## License

Copyright © OneConnect Team
