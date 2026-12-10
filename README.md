# OneConnect Deployment

Everything needed to deploy **Onibex OneConnect** on Kubernetes: Helm charts, cloud-specific values, infrastructure as code and install scripts, for AWS (EKS), Azure (AKS) and Google Cloud (GKE).

## Contents

| Path | What it is |
|---|---|
| [`charts/oneconnect`](charts/oneconnect) | The OneConnect platform: API gateway, auth, builder, catalogs (CWC backend), email, logs, metrics, frontend, OpenTelemetry collector and the MariaDB database |
| [`charts/kafka-platform`](charts/kafka-platform) | Kafka in KRaft mode with Strimzi (node pool and cluster), Schema Registry and AKHQ. The builder creates a Kafka Connect deployment per workspace |
| [`terraform/aws`](terraform/aws) | Terraform for AWS: the VPC, the EKS cluster and its nodes, the `gp3` StorageClass and the AWS Load Balancer Controller *(Azure and Google Cloud: coming next)* |
| `scripts/` | Install and operation scripts *(coming next)* |
| [OneConnect documentation](https://github.com/Onibex/oneconnect-docs) | Step-by-step installation guides: [AWS (EKS)](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/AWS/SmartGateway_Helm_Chart_AWS.md) and [Azure (AKS)](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/Azure/SmartGateway_Helm_Chart_Azure.md) |

Both charts include values files per cloud:

| Cloud | Kubernetes | Values |
|---|---|---|
| AWS | EKS | `values-aws.yaml` |
| Azure | AKS | `values-azure.yaml` |
| Google Cloud | GKE | `values-gcp.yaml` |

## Install order

Run every command from the root of this repository.

1. **The Kubernetes cluster.**
   - On AWS, create it with [`terraform/aws`](terraform/aws). It also installs the `gp3` StorageClass and the AWS Load Balancer Controller that `values-aws.yaml` expects.
   - On Azure and Google Cloud, the cluster must already exist.
2. **Strimzi operator** `0.51.0`, in the `kafka` namespace.
3. **`charts/kafka-platform`**, in the `kafka` namespace. Wait until the Kafka cluster is `Ready`.
4. **`charts/oneconnect`**, in the `oneconnect` namespace. Use `--timeout 20m`: the services take about 5 minutes to become ready, and then a post-install job connects the frontend to the API gateway.

The namespaces `oneconnect`, `kafka` and `datasynchub` are fixed: the builder and the API gateway expect them.

The step-by-step guides, with the commands for each cloud, are in the OneConnect documentation: [AWS (EKS)](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/AWS/SmartGateway_Helm_Chart_AWS.md) and [Azure (AKS)](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/Azure/SmartGateway_Helm_Chart_Azure.md). Check the [installation requirements](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/Installation_Requirements.md) first. The secrets template is in [`charts/oneconnect/DEPLOYMENT.md`](charts/oneconnect/DEPLOYMENT.md).

## Secrets

No credentials are stored in this repository, and none should ever be committed. Pass them with `--set`, with a `secrets.local.yaml` file (ignored by git), or through Secrets you manage (`database.existingSecret`, `appSecrets.existingSecret`):

- `database.rootPassword` and `database.password`;
- `appSecrets.jwtSecret`, `appSecrets.softToken` and `appSecrets.emailPassword`;
- `defaultAccounts.adminPassword` and `defaultAccounts.defaultUserPassword`: the passwords of the two accounts of the console, `administrator@oneconnect.com` and `poc@onibex.com`. They are always values, also with `appSecrets.existingSecret`, because Helm hashes them;
- optional: `dockerHub.createSecret=true` with `dockerHub.username` and `dockerHub.token`, only to pull with your own Docker Hub account. The images are public, so the default needs no account.

## Default Local Kafka connection

The OneConnect chart creates a ready-to-use Kafka connection, **Default Local Kafka**, that points to the Kafka of `kafka-platform`. Disable it with `--set defaultLocalKafka.enabled=false` if the platform will only use an external Kafka. See [`charts/oneconnect/README.md`](charts/oneconnect/README.md).

## Documentation

See the OneConnect documentation hub: https://github.com/Onibex/oneconnect-docs

## License

Copyright (c) 2026 Onibex, LLC. Source-available under the PolyForm Strict License 1.0.0 or the PolyForm Free Trial License 1.0.0, at your option. See [`LICENSE.md`](LICENSE.md). For commercial licenses, see [`COMMERCIAL-LICENSE.md`](COMMERCIAL-LICENSE.md).
