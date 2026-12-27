# Compute Module

## Overview

This module runs the application tier: a Launch Template that
turns a plain Ubuntu AMI into a fully configured app instance at
boot, and an Auto Scaling Group that keeps the right number of
those instances healthy across two Availability Zones, attached
to the ALB target group and scaled by CPU target tracking.

There is no golden image and no configuration management tool.
Every instance builds itself from the same script, so any
instance can be terminated and replaced at any time — which the
fault-injection scenarios in `incidents/` rely on.

## What It Creates

| Resource | Purpose |
|---|---|
| `aws_launch_template` | Instance blueprint: AMI, type, IAM profile, security group, encrypted root volume, IMDSv2, user data |
| `aws_autoscaling_group` | Desired capacity across the private app subnets, ELB health checks, rolling instance refresh |
| `aws_autoscaling_attachment` | Registers ASG instances in the ALB target group |
| `aws_autoscaling_policy` | Target tracking on average CPU (default target 60%) |
| 3 × `aws_cloudwatch_log_group` | Nginx access, Nginx error, and app logs (14-day retention) |

## Launch Template

- **No public IP**, ever: `associate_public_ip_address = false`,
  and the app security group is the only one attached.
- **Root volume**: gp3, 16 GiB by default, encrypted with the
  project KMS Customer Managed Key, deleted on termination.
  Instances are disposable; nothing of value lives on the disk.
- **IMDSv2 required**: `http_tokens = "required"` with hop limit
  1, so instance metadata cannot be read through a plain GET —
  the standard SSRF-to-credentials path is closed.
- **IAM instance profile** from the security module: SSM access,
  CloudWatch Agent, and read access to exactly one secret.
- **Tags** are specified separately for the instance and its
  volume, so cost and ownership are visible for both.
- `create_before_destroy` so a replacement template exists before
  the old one goes away.

## User Data: How an Instance Builds Itself

The bootstrap script (`user_data.sh`) is rendered by Terraform's
`templatefile` with the environment's values and the application
code itself embedded, then compressed with `base64gzip` — the
rendered script exceeds EC2's 16 KB user data limit
uncompressed, and cloud-init unpacks it on first boot. Embedding
the app means instances need no S3 bucket, no Git access, and no
artifact service to come up; everything arrives with the Launch
Template.

The script runs five functions in order:

### 1. `install_packages`

```bash
apt-get update -y
apt-get install -y nginx curl python3 python3-venv
```

This is why the app security group allows egress on 80, 443, and
53: without package-repository and DNS access, bootstrap dies
here (see Incident 001). `DEBIAN_FRONTEND=noninteractive` and
`set -euxo pipefail` make the script fail loudly instead of
hanging on a prompt or continuing half-configured.

### 2. `deploy_app_files`

Writes the three application files that Terraform embedded into
the script: `app.py` and `requirements.txt` to
`/opt/cloudops-app/`, and the static frontend to
`/var/www/html/index.html`. Quoted heredoc delimiters
(`<<'PYEOF'`) prevent the shell from expanding anything inside
the code.

### 3. `setup_nginx`

Writes the Nginx site: serve the static frontend on the app
port, proxy `/api/` to Flask on `127.0.0.1:5000`, and pass the
standard forwarding headers (`Host`, `X-Real-IP`,
`X-Forwarded-For`, `X-Forwarded-Proto`). Nginx is enabled and
started **before** the slower Python install, so the frontend
serves early; `/api/` returns 502 until Flask is up, which keeps
the ALB health check (`/api/health`) failing until the instance
is genuinely ready. The health check therefore proves the whole
stack on the instance, not just the web server.

### 4. `setup_app_service`

- Creates a Python virtual environment and installs the app's
  dependencies into it — isolated from system Python.
- Writes `/etc/cloudops-app.env` with the database host, port,
  name, secret ARN, and region, `chmod 600`. **The password is
  never in this file**: the app reads it from Secrets Manager
  using the instance profile at runtime.
- Creates a dedicated unprivileged system user (`cloudops`,
  no home, `nologin` shell). Flask never runs as root.
- Installs the systemd unit: Gunicorn with 2 workers bound to
  localhost only, `Restart=always` with a 5-second delay, logs
  appended to `/var/log/cloudops-app.log`, and an
  `ExecStartPre` that initializes the database schema before the
  app accepts traffic.
- Configures log rotation for the app log (daily, keep 7,
  compressed, `copytruncate` so the running process keeps its
  file handle).
- Reloads systemd, enables the service at boot, and starts it.

### 5. `setup_cloudwatch_agent`

Downloads and installs the CloudWatch Agent, then writes its
configuration:

- **Metrics** every 60 seconds into a namespace named after the
  environment: CPU, memory, and root-disk usage — the signals
  EC2 does not provide natively. Dimensions include both
  `InstanceId` and `AutoScalingGroupName`, with aggregation by
  ASG so alarms can watch the fleet, not just single instances.
- **Logs**: Nginx access, Nginx error, and the app log, each to
  its own log group with a stream per instance. This is what
  makes log-based alarms (app errors, database failures)
  possible.

Finally the agent is started with that configuration. From this
point the instance is observable, which is a precondition for
being considered healthy in this platform.

## Auto Scaling Group

| Setting | Default | Why |
|---|---|---|
| Min / desired / max | 2 / 2 / 4 | Survive one AZ or instance loss; headroom to double under load |
| Subnets | Private app, both AZs | No direct internet exposure |
| Health check type | `ELB` | The ALB target group decides health, not just EC2 status |
| Grace period | 600s | Covers apt + pip bootstrap before health verdicts count |
| Launch template version | `latest_version` | Template changes roll out automatically |
| Instance refresh | Rolling, min healthy 100%, max 150%, warmup 300s | Replace instances without dropping below full capacity |
| Group metrics | Desired, in-service, pending, terminating | Feeds the capacity-shortage alarm and dashboard |

Two details matter:

- **Grace period runs from launch, not from failure.** It exists
  so a still-bootstrapping instance is not killed for failing
  health checks it cannot pass yet. Once an instance is in
  service, a failed health check replaces it quickly.
- **`latest_version`, not `$Latest`.** Referencing the concrete
  version is what lets Terraform detect template changes and
  trigger an automatic instance refresh.

## Scaling Policy

Target tracking on `ASGAverageCPUUtilization` with a 60% target
and scale-in enabled. AWS manages the underlying alarms:
scale-out reacts to a few minutes above target, scale-in waits
much longer below it, which prevents flapping. Incident 006
measured this end to end: 2 → 4 instances under CPU stress,
then back to 2 after the load ended.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming AWS resources |
| `project_name` | `string` | — (required) | Project name shown on the web page |
| `common_tags` | `map(string)` | `{}` | Common tags applied to AWS resources |
| `ami_id` | `string` | — (required) | AMI ID for the EC2 instances |
| `instance_type` | `string` | `"t3.micro"` | EC2 instance type |
| `app_port` | `number` | `80` | Port Nginx listens on (validated) |
| `private_app_subnet_ids` | `list(string)` | — (required) | Private app subnets for the ASG |
| `app_security_group_id` | `string` | — (required) | App security group from the security module |
| `ec2_instance_profile_name` | `string` | — (required) | IAM instance profile from the security module |
| `kms_key_arn` | `string` | — (required) | KMS key encrypting the root EBS volume |
| `target_group_arn` | `string` | — (required) | ALB target group to attach the ASG to |
| `root_volume_size` | `number` | `16` | Root EBS volume size in GiB |
| `asg_min_size` | `number` | `2` | Minimum instances |
| `asg_desired_capacity` | `number` | `2` | Desired instances (validated within min/max) |
| `asg_max_size` | `number` | `4` | Maximum instances |
| `asg_cpu_target` | `number` | `60` | Target average CPU % (validated) |
| `health_check_grace_period` | `number` | `600` | Seconds after launch before health checks count |
| `log_retention_in_days` | `number` | `14` | Retention for the Nginx/app log groups |
| `aws_region` | `string` | — (required) | Region the instances run in |
| `db_host` | `string` | — (required) | Hostname of the RDS instance |
| `db_port` | `number` | `3306` | Port the database listens on |
| `db_name` | `string` | `"cloudops"` | Name of the initial database |
| `db_secret_arn` | `string` | — (required) | Secrets Manager secret holding DB credentials |

## Outputs

| Name | Description |
|---|---|
| `launch_template_id` | ID of the app launch template |
| `launch_template_latest_version` | Latest launch template version |
| `autoscaling_group_name` | Name of the app Auto Scaling Group |
| `autoscaling_group_arn` | ARN of the app Auto Scaling Group |
| `cpu_scaling_policy_arn` | ARN of the CPU target tracking policy |
| `nginx_access_log_group_name` | CloudWatch log group for Nginx access logs |
| `nginx_error_log_group_name` | CloudWatch log group for Nginx error logs |
| `app_log_group_name` | CloudWatch log group for the Flask app logs |

## Usage

```hcl
module "compute" {
  source = "../../modules/compute"

  name_prefix = local.name_prefix
  project_name = var.project_name
  common_tags  = local.common_tags

  ami_id                    = var.ami_id
  private_app_subnet_ids    = values(module.networking.private_app_subnet_ids)
  app_security_group_id     = module.security.app_security_group_id
  ec2_instance_profile_name = module.security.ec2_instance_profile_name
  kms_key_arn               = module.security.kms_key_arn
  target_group_arn          = module.alb.target_group_arn

  aws_region    = var.aws_region
  db_host       = module.database.db_address
  db_port       = var.db_port
  db_name       = module.database.db_name
  db_secret_arn = module.database.app_user_secret_arn
}
```

## Design Decisions

### Self-building instances instead of a golden image

Bootstrap takes minutes instead of seconds, and depends on
package repositories being reachable. In exchange, the entire
instance definition is readable code in this repository, every
replacement is identical by construction, and there is no AMI
pipeline to maintain. For this platform's purpose — observable,
breakable, replaceable instances — that tradeoff is deliberate.

### Health means the application, not the web server

The ALB health check targets `/api/health`, served by Flask
through Nginx. A dead application makes the instance unhealthy
and gets it replaced (Incident 003), while a database outage
does not — `/api/health` does not touch the database, so an RDS
failure cannot cascade into instance replacement (Incident 004).

### Disposable instances

Encrypted root volume deleted on termination, no local state,
credentials fetched from Secrets Manager at runtime. Terminating
any instance is a non-event (Incident 002), which is exactly the
property the Auto Scaling design depends on.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
