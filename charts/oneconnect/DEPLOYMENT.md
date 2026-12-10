# Deploying OneConnect

The step-by-step installation guides are in the OneConnect documentation:

- [Install the OneConnect Smart Gateway on AWS (Amazon EKS)](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/AWS/SmartGateway_Helm_Chart_AWS.md), with the Terraform of [`terraform/aws`](../../terraform/aws) or an existing cluster.
- [Install the OneConnect Smart Gateway on Azure (AKS)](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/Azure/SmartGateway_Helm_Chart_Azure.md).
- [Installation Requirements](https://github.com/Onibex/oneconnect-docs/blob/main/Smart_Gateway/Installation_Requirements.md): the decisions, permissions, quotas, network ports and SAP side to prepare first.

The install order and the fixed namespaces are summarized in the [repository README](../../README.md#install-order). This page keeps the secrets template that both guides use.

## Secrets template

No credentials are stored in this repository. Before installing, create these files **outside git** (both names are in `.gitignore`) and generate fresh values with `openssl rand -hex 32`. The paths are relative to the root of the repository.

`charts/oneconnect/secrets.local.yaml` (OneConnect chart):

```yaml
database:
  rootPassword: "<random>"
  password: "<random>"
appSecrets:
  jwtSecret: "<random, 64 hex chars>"
  softToken: "<random>"
  emailPassword: ""   # optional: SMTP password or API key of the email service
defaultAccounts:
  adminPassword: "<password of administrator@oneconnect.com>"
  defaultUserPassword: "<password of poc@onibex.com>"
```

The two `defaultAccounts` passwords are the ones you log in to the console with, so do not generate them with `openssl rand -hex`: they need 12 to 64 characters, with an uppercase letter, a lowercase letter, a number and a special character, but without `"` or `\`: YAML treats them specially between double quotes, and the saved password would not be the one you type to log in. The chart sets them on every `helm install` and `helm upgrade`. To change one, change it in this file and run `helm upgrade`.

The container images are public on Docker Hub, so no account or token is needed. Optionally, to pull them with your own Docker Hub account (for example, if many nodes share one public IP and reach the anonymous pull limit), add to the same file:

```yaml
dockerHub:
  createSecret: true
  username: "<your Docker Hub username>"
  token: "<your Docker Hub access token>"
```

`charts/kafka-platform/secrets.local.yaml` (AKHQ, only when `kafka-platform` is installed):

```yaml
akhq:
  security:
    jwtSecret: "<random, min 32 chars>"
    users:
      - username: admin
        password: "<sha256 of the admin password>"   # printf '%s' 'pwd' | sha256sum
        groups: [admin]
```

Pass the files with `-f` on every `helm install` and `helm upgrade`, with the same values each time: the database keeps the passwords it was created with.

Alternatively, create the Secrets yourself (e.g. synced from AWS Secrets Manager with External Secrets)
and set `database.existingSecret` / `appSecrets.existingSecret`. The chart refuses to render if a required
secret is missing.
