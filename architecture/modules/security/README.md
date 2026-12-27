# Security Module

## Overview

This module owns the platform's security boundaries: the three
security groups that chain the tiers together, the IAM role the
application instances run with, and the KMS Customer Managed Key
used to encrypt storage and secrets.

The design follows one rule: **every component can reach only
what it must, and identity is scoped to a single purpose.**

## Security Group Chain

Traffic flows through a chain of trust. Each tier accepts
connections from exactly one source — the tier in front of it —
referenced by security group, never by CIDR:

```text
CloudFront --443--> [ALB SG] --app_port--> [App SG] --db_port--> [Database SG]
```

| Security group | Ingress | Egress |
|---|---|---|
| ALB | TCP 443 from the CloudFront managed prefix list only | App port to the App SG only |
| App | App port from the ALB SG only | 443 (AWS APIs, SSM), 80 (Ubuntu packages), 53 UDP+TCP (DNS), DB port to the Database SG |
| Database | DB port from the App SG only | None |

Notes on the rules:

- **The ALB is not publicly reachable.** Its only ingress is the
  AWS-managed prefix list `com.amazonaws.global.cloudfront.origin-facing`,
  so origin traffic can come from CloudFront and nowhere else.
  Combined with the origin-verify header enforced by the ALB
  module, direct-to-origin access is blocked at two layers.
- **HTTPS only on the ALB.** CloudFront talks to the origin over
  HTTPS, and the prefix list expands to many rules; adding an
  HTTP rule as well would exceed the per-security-group rule
  quota. The HTTP listener still exists for redirects, but no
  rule lets the internet reach it.
- **DNS needs both UDP and TCP.** Normal lookups use UDP; large
  responses are truncated and retried over TCP. A security group
  rule carries a single protocol, so these are two rules — the
  only alternative, all protocols, would break least privilege.
- **Port 80 egress exists for `apt`.** Ubuntu package
  repositories are reached over HTTP through the NAT Gateways.
  Without it, instance bootstrap fails. (This was learned the
  hard way — see Incident 001.)
- **The database security group has no egress rules.** It can
  answer connections from the app tier and initiate nothing.

All rules are standalone `aws_vpc_security_group_*_rule`
resources, so rules can be added, removed, or audited
independently without replacing the groups. Groups use
`name_prefix` with `create_before_destroy` for the same reason.

## IAM: Instance Identity

One role (`ec2_role`) and instance profile for all application
instances, assumable only by EC2. Permissions are deliberately
minimal:

| Permission | Purpose | Toggle |
|---|---|---|
| `AmazonSSMManagedInstanceCore` | Shell access via SSM Session Manager — there is no SSH, no bastion, no open port 22 anywhere | `enable_ssm_access` (default `true`) |
| `CloudWatchAgentServerPolicy` | Send metrics and logs from the CloudWatch Agent | `enable_cloudwatch_agent` (default `true`) |
| Inline policy: `secretsmanager:GetSecretValue` on **one** secret ARN | Read the application database credentials | `enable_db_secret_access` (default `false`) |
| Inline policy: `kms:Decrypt` on the project key, conditioned on `kms:ViaService = secretsmanager.<region>.amazonaws.com` | The secret is encrypted with the project KMS key; decrypt is allowed only when the call comes through Secrets Manager | Same toggle |

The instances can read exactly one secret — the least-privilege
application database user — and cannot read the RDS master
secret, list secrets, or decrypt anything else with the key.

### Why the boolean toggle is separate from the ARN

`enable_db_secret_access` exists because Terraform's `count`
cannot depend on a value known only after apply, and the secret
ARN is created by the database module during the same apply. The
boolean is the switch (known at plan time); `db_secret_arn` is
the value. Both default to off/null: **the module grants nothing
until the root module explicitly asks**, which is the
least-privilege default for a reusable module.

## KMS: Encryption Key

One Customer Managed Key encrypts the platform's data at rest:
EBS volumes, the RDS instance, and the application secret.

- **Automatic rotation** enabled (default period 365 days).
- **Deletion window** default 30 days, so key deletion is never
  instant or accidental.
- **Key policy** delegates administration to account IAM
  (standard `EnableIAMPermissions` statement) and additionally
  allows the Auto Scaling service-linked role to use the key and
  create grants for AWS resources. Without those two statements,
  Auto Scaling cannot launch instances with KMS-encrypted EBS
  volumes.
- An **alias** (`alias/<name_prefix>`) gives the key a stable,
  human-readable name.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming AWS resources |
| `vpc_id` | `string` | — (required) | ID of the VPC the security groups belong to |
| `common_tags` | `map(string)` | `{}` | Common tags applied to AWS resources |
| `app_port` | `number` | `80` | Port the application listens on (validated 1–65535) |
| `db_port` | `number` | `3306` | Port the database listens on (validated 1–65535) |
| `enable_ssm_access` | `bool` | `true` | Attach `AmazonSSMManagedInstanceCore` for Session Manager access |
| `enable_cloudwatch_agent` | `bool` | `true` | Attach `CloudWatchAgentServerPolicy` for metrics and logs |
| `kms_deletion_window_in_days` | `number` | `30` | KMS deletion waiting period (validated 7–30) |
| `kms_rotation_period_in_days` | `number` | `365` | KMS automatic rotation period (validated 90–2560) |
| `db_secret_arn` | `string` | `null` | ARN of the one secret the app may read |
| `enable_db_secret_access` | `bool` | `false` | Grant secret-read access (separate from the ARN — see above) |
| `aws_region` | `string` | `"us-east-1"` | Region used to scope the KMS `ViaService` condition |

## Outputs

| Name | Description |
|---|---|
| `alb_security_group_id` | ID of the ALB security group |
| `app_security_group_id` | ID of the application security group |
| `database_security_group_id` | ID of the database security group |
| `ec2_iam_role_name` | Name of the IAM role for EC2 app instances |
| `ec2_iam_role_arn` | ARN of the IAM role for EC2 app instances |
| `ec2_instance_profile_name` | Instance profile to attach to EC2 instances |
| `ec2_instance_profile_arn` | ARN of the instance profile |
| `kms_key_id` | ID of the KMS Customer Managed Key |
| `kms_key_arn` | ARN of the KMS Customer Managed Key |
| `kms_key_alias` | Alias of the KMS Customer Managed Key |

## Usage

```hcl
module "security" {
  source = "../../modules/security"

  name_prefix = local.name_prefix
  common_tags = local.common_tags
  vpc_id      = module.networking.vpc_id

  app_port = var.app_port
  db_port  = var.db_port

  # Grant read access to the application database secret only
  enable_db_secret_access = true
  db_secret_arn           = module.database.app_user_secret_arn
  aws_region              = var.aws_region
}
```

## Design Decisions

### Referenced security groups, not CIDRs

Tier-to-tier rules reference the source security group. If
instances are replaced or subnets change, the rules stay correct
without edits, and the rule itself documents the intended
relationship: "database traffic from the app tier only."

### No SSH, ever

There is no port 22 rule in this module and no bastion host in
the architecture. All instance access goes through SSM Session
Manager, which is IAM-authenticated, auditable, and needs no
inbound ports.

### Secrets access is one ARN, not a pattern

The inline policy names the exact secret ARN — no wildcards, no
prefix matching. A compromised instance can read its own
database credentials and nothing else. The paired `kms:Decrypt`
statement is conditioned on the Secrets Manager service, so the
key cannot be used to decrypt arbitrary data directly.

### Defaults grant nothing

Every permission that can be off, starts off. The root module
opts in explicitly. A reusable security module should never
surprise its consumer with access they did not ask for.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
