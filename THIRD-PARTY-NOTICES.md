# Third-Party Notices

**Onibex OneConnect - Deployment**
Copyright (c) 2026 Onibex, LLC. All rights reserved.

This repository is source-available under [LICENSE.md](LICENSE.md) (PolyForm Strict 1.0.0 / PolyForm Free Trial 1.0.0). That license covers only Onibex's own files in this repository: the Helm charts and their values files, the Terraform configuration and the documentation.

This repository contains no third-party code. The charts and the Terraform configuration download and run the third-party components below, and each one keeps its own license. Nothing in LICENSE.md relicenses them.

## Container images deployed by the charts

| Component | Image | Used by | License |
|---|---|---|---|
| MariaDB | `mariadb:12.3.3` | `charts/oneconnect`: the `wait-for-database` init container and two configuration jobs | GPL-2.0 |
| Confluent Schema Registry | `confluentinc/cp-schema-registry:7.6.0` | `charts/kafka-platform` | Confluent Community License 1.0 |
| AKHQ | `tchiotludo/akhq:0.27.0` | `charts/kafka-platform` | Apache-2.0 |
| OpenTelemetry Collector | `otel/opentelemetry-collector:0.162.0` | `charts/oneconnect` | Apache-2.0 |
| kubectl | `bitnami/kubectl`, pinned by digest | `charts/oneconnect`: the hook that sets the API address of the frontend | Apache-2.0 |

## Installed separately

| Component | Used by | License |
|---|---|---|
| Strimzi operator 0.51.0 and its Apache Kafka 4.2.0 images | `charts/kafka-platform` | Apache-2.0 |

## Used by `terraform/aws`

| Component | License |
|---|---|
| `terraform-aws-modules` modules: `vpc`, `eks` and `iam` | Apache-2.0 |
| HashiCorp providers: `aws`, `kubernetes` and `helm` | MPL-2.0 |
| AWS Load Balancer Controller Helm chart (`eks-charts`) | Apache-2.0 |
| Amazon EKS add-ons: CoreDNS, kube-proxy, Amazon VPC CNI and Amazon EBS CSI driver | Apache-2.0 |

## Onibex images

The `onibexenjoy/*` images are Onibex software, distributed separately from this repository under Onibex's terms. This repository only references them.
