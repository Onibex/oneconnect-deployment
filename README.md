# OneConnect Deployment

Everything needed to deploy **Onibex OneConnect** on Kubernetes: Helm charts, cloud-specific values, infrastructure as code and install scripts, for AWS (EKS), Azure (AKS) and Google Cloud (GKE).

## Contents

| Path | What it is |
|---|---|
| [`charts/oneconnect`](charts/oneconnect) | The OneConnect platform: API gateway, auth, builder, catalogs (CWC backend), email, logs, metrics, frontend, OpenTelemetry collector and the MariaDB database |
| [`charts/kafka-platform`](charts/kafka-platform) | Kafka in KRaft mode with Strimzi (node pool and cluster), Schema Registry and AKHQ. The builder creates a Kafka Connect deployment per workspace |
| `terraform/` | Infrastructure as code per cloud *(coming next: AWS / EKS first)* |
| `scripts/` | Install and operation scripts *(coming next)* |
| `docs/` | Step-by-step guides per cloud *(coming next)* |

Both charts include values files per cloud:

| Cloud | Kubernetes | Values |
|---|---|---|
| AWS | EKS | `values-aws.yaml` |
| Azure | AKS | `values-azure.yaml` |
| Google Cloud | GKE | `values-gcp.yaml` |

## Install order

Run every command from the root of this repository.

1. **Strimzi operator** `0.51.0`, in the `kafka` namespace.
2. **`charts/kafka-platform`**, in the `kafka` namespace. Wait until the Kafka cluster is `Ready`.
3. **`charts/oneconnect`**, in the `oneconnect` namespace. Use `--timeout 15m`: the services take about 5 minutes to become ready.

The namespaces `oneconnect`, `kafka` and `datasynchub` are fixed: the builder and the API gateway expect them.

The full procedure, with the commands for each cloud, is in [`charts/oneconnect/DEPLOYMENT.md`](charts/oneconnect/DEPLOYMENT.md).

## Secrets

No credentials are stored in this repository, and none should ever be committed. Pass them with `--set`, with a `secrets.local.yaml` file (ignored by git), or through Secrets you manage (`database.existingSecret`, `appSecrets.existingSecret`):

- `dockerHub.token`: pull token for the private images;
- `database.rootPassword` and `database.password`;
- `appSecrets.jwtSecret`, `appSecrets.softToken` and `appSecrets.emailPassword`.

## Default Local Kafka connection

The OneConnect chart creates a ready-to-use Kafka connection, **Default Local Kafka**, that points to the Kafka of `kafka-platform`. Disable it with `--set defaultLocalKafka.enabled=false` if the platform will only use an external Kafka. See [`charts/oneconnect/README.md`](charts/oneconnect/README.md).

## License

Copyright (c) 2026 Onibex, LLC. Source-available under the PolyForm Strict License 1.0.0 or the PolyForm Free Trial License 1.0.0, at your option. See [`LICENSE.md`](LICENSE.md). For commercial licenses, see [`COMMERCIAL-LICENSE.md`](COMMERCIAL-LICENSE.md).
