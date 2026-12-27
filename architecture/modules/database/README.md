# Database Module

## Overview

This module provisions the data tier: an RDS MySQL instance in
the private database subnets with Multi-AZ standby, encrypted
storage, automated backups, Enhanced Monitoring, and log
exports — plus the least-privilege application database user and
its Secrets Manager secret.

The database is reachable from exactly one place: the
application tier, through the database security group. It has no
public address, no internet route, and no credentials anywhere
in code.

## What It Creates

| Resource | Purpose |
|---|---|
| `aws_db_instance` | RDS MySQL, Multi-AZ, gp3 storage with autoscaling |
| `aws_db_subnet_group` | Places RDS in the private DB subnets across both AZs |
| `aws_db_parameter_group` | Slow query logging for troubleshooting |
| `aws_iam_role` + policy | Enhanced Monitoring service role |
| `random_password` | Generated password for the application DB user |
| `aws_secretsmanager_secret` + version | Application credentials, KMS-encrypted |

## Instance Configuration

| Setting | Value | Notes |
|---|---|---|
| Engine | MySQL 8.4 (default) | Current LTS; 8.0 left standard support, which would add Extended Support charges |
| Instance class | `db.t3.micro` (default) | Burstable, sized for dev; 1 GiB RAM |
| Storage | gp3, 20 GiB, autoscale to 100 GiB | Grows automatically instead of failing full |
| Encryption | KMS Customer Managed Key | Same project key as EBS and secrets |
| Public access | `false` | Private subnets only |
| Multi-AZ | Required input | Synchronous standby in the other AZ |
| Backups | 7 days, 03:00–04:00 UTC | Point-in-time recovery window |
| Maintenance | Sun 04:30–05:30 UTC | After the backup window |
| Minor upgrades | Automatic | Major upgrades allowed explicitly |
| Deletion protection | `false` (default) | Dev teardown workflow; enable in production |
| Final snapshot | Skipped (default) | Dev data is disposable; see below |

## Multi-AZ

With `multi_az = true`, RDS keeps a synchronous standby in the
second AZ. Every committed write exists on both copies, so
failover loses no data (RPO 0). On failure, RDS promotes the
standby and flips the DNS behind the **same endpoint** — the
application reconnects with no configuration change. Measured
in Incident 005: ~11 seconds of user-visible interruption.

Multi-AZ is an availability feature, not a backup: it does not
protect against deletion or corruption. That is what the 7-day
automated backups are for.

## Credentials: Two Users, Two Secrets

### Master user — administration only

`manage_master_user_password = true` makes RDS generate the
master password, store it in Secrets Manager, and rotate it
automatically. No human knows it, no code contains it, and the
application instances **cannot read it** — their IAM policy
names a different secret.

### Application user — least privilege

The application connects as `cloudops_app` (default), a user
with only the grants it needs (`SELECT`/`INSERT` on the notes
table, `CREATE` for schema initialization — no `UPDATE`,
`DELETE`, `DROP`, or `GRANT`). This module generates its
32-character password and stores it in a dedicated Secrets
Manager secret, encrypted with the project KMS key. The
instance role can read exactly that one secret (see the
security module), with KMS decrypt scoped through Secrets
Manager.

Two honest tradeoffs, documented in the code:

- The generated password also lives in **Terraform state**,
  which is why encrypted remote state matters.
- The secret uses `recovery_window_in_days = 0` so teardown /
  startup cycles can recreate it immediately instead of waiting
  out a deletion window. In production this would be 7–30 days.

The database user itself must be created inside MySQL after RDS
exists; that bootstrap is automated in the project's startup
script, since the private database is only reachable from
inside the VPC.

## Observability

- **Enhanced Monitoring** every 60 seconds via a dedicated IAM
  role: OS-level metrics (CPU, memory, IO) beyond the standard
  CloudWatch set.
- **Log exports** to CloudWatch: `error`, `general`, and
  `slowquery`.
- **Slow query log** enabled in the parameter group with
  `long_query_time = 2` seconds, feeding the slowquery export.
- **Performance Insights** is behind a toggle and off by
  default: it is not supported on `db.t3.micro`/`small`, and
  enabling it there fails at apply time. Turn it on only with a
  larger instance class.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming AWS resources |
| `common_tags` | `map(string)` | `{}` | Common tags applied to AWS resources |
| `private_db_subnet_ids` | `list(string)` | — (required) | Private database subnets |
| `database_security_group_id` | `string` | — (required) | Database security group from the security module |
| `kms_key_arn` | `string` | — (required) | KMS key for storage and secret encryption |
| `db_port` | `number` | `3306` | Port the database listens on |
| `engine_version` | `string` | `"8.4"` | MySQL engine version |
| `instance_class` | `string` | `"db.t3.micro"` | RDS instance class |
| `allocated_storage` | `number` | `20` | Allocated storage in GiB |
| `max_allocated_storage` | `number` | `100` | Storage autoscaling ceiling in GiB |
| `db_name` | `string` | `"cloudops"` | Name of the initial database |
| `master_username` | `string` | `"admin"` | Master username |
| `multi_az` | `bool` | — (required) | Deploy a standby in another AZ |
| `backup_retention_period` | `number` | `7` | Days of automated backups |
| `deletion_protection` | `bool` | `false` | Deletion protection |
| `skip_final_snapshot` | `bool` | `true` | Skip final snapshot on deletion |
| `enable_performance_insights` | `bool` | `false` | Performance Insights (unsupported on db.t3.micro/small) |
| `app_username` | `string` | `"cloudops_app"` | Least-privilege application DB user |

`multi_az` has no default on purpose: the availability/cost
tradeoff (standby roughly doubles instance cost) should be an
explicit decision at the root, never an accident of a default.

## Outputs

| Name | Description |
|---|---|
| `db_instance_id` | RDS instance **identifier** (the CloudWatch dimension value) |
| `db_instance_arn` | ARN of the RDS instance |
| `db_endpoint` | Connection endpoint (host:port) |
| `db_address` | Hostname of the RDS instance |
| `db_port` | Port of the RDS instance |
| `db_name` | Name of the initial database |
| `master_username` | Master username |
| `master_user_secret_arn` | Secrets Manager secret holding the master password |
| `app_username` | Least-privilege application DB user |
| `app_user_secret_arn` | Secrets Manager secret holding the app credentials |

Note on `db_instance_id`: it outputs the instance **identifier**
(`cloudops-platform-dev-mysql`), not the internal resource ID.
CloudWatch RDS metrics are dimensioned by identifier; using the
internal ID produces empty dashboards and alarms that never
fire.

## Usage

```hcl
module "database" {
  source = "../../modules/database"

  name_prefix = local.name_prefix
  common_tags = local.common_tags

  private_db_subnet_ids      = values(module.networking.private_db_subnet_ids)
  database_security_group_id = module.security.database_security_group_id
  kms_key_arn                = module.security.kms_key_arn

  db_port  = var.db_port
  multi_az = var.db_multi_az
}
```

## Design Decisions

### The application never holds master credentials

A compromised instance yields a user that can read and insert
notes — not one that can drop the database, create users, or
read every table. Master credentials exist only for
administration and schema work, are rotated by RDS, and are
unreadable from the app tier.

### Engine version chosen by support lifecycle

MySQL 8.4 is the current LTS. Running 8.0 past its standard
support window would silently add RDS Extended Support charges
per vCPU-hour — a cost that dwarfs this instance. Engine
versions are a billing decision as much as a technical one.

### Disposable by default, explicit for production

Deletion protection off, final snapshot skipped, secret
recovery window zero: the dev stack is designed to be destroyed
and rebuilt daily to control cost, accepting that dev data does
not survive teardown. Every one of those settings is a variable,
and the production values are the opposite.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
| Random provider | `~> 3.6` |
