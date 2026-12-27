# Monitoring Module

## Overview

This module is the platform's observability layer: one SNS topic
for notifications, 14 CloudWatch alarms covering every tier, two
log-based metric filters that turn application logs into alarms,
ASG lifecycle notifications, a cost budget guardrail, and a
single dashboard that shows the whole system on one screen.

The design goal is not maximum alarms. It is that **every alarm
answers a different operational question**, and together they
identify which layer is failing within minutes.

## Notifications

All alarms publish to one SNS topic, with an optional email
subscription (`notification_email`). Both `alarm_actions` and
`ok_actions` are wired, so recovery is announced as clearly as
failure — an alarm that fires and later clears tells a complete
story in the inbox.

Two operational notes:

- Email subscriptions must be confirmed from the inbox after
  each creation. Because teardown destroys the topic, the
  confirmation step repeats after every startup.
- ASG lifecycle notifications (launch, terminate, and their
  error variants) publish to the same topic. These exist
  because fast self-healing can outrun alarm evaluation: an
  instance can fail, be replaced, and recover before any alarm
  fires (Incidents 002 and 003). Lifecycle events make even
  silent recoveries visible.

## Alarms

### Load balancer and application

| Alarm | Condition | Question it answers |
|---|---|---|
| `unhealthy-hosts` | ≥1 unhealthy target, 2×1 min | Is an instance failing health checks? |
| `target-5xx-rate` | 5xx > 5% of requests (min 20 requests), 2×5 min | Are users seeing server errors? |
| `target-4xx-rate` | 4xx > 20% of requests (min 20), 2×5 min | Client errors, scanning, or a broken deploy? |
| `latency-p95-high` | p95 response time > 2s, 2×5 min | Is the slow tail hurting users? |
| `app-errors` | ≥5 app log errors / 5 min | Is the application itself failing? |
| `db-connection-failures` | ≥3 DB failures in app logs / 5 min | Can the app reach the database? |

Error **rates** are alarmed instead of raw counts, with a
minimum request volume in the expression
(`IF(requests >= 20, rate, 0)`), so a quiet system with one
error does not page anyone and a busy system cannot hide a real
error ratio. Latency uses **p95**, not the average, because
averages hide exactly the slow requests users feel.

### Compute capacity

| Alarm | Condition | Question it answers |
|---|---|---|
| `asg-cpu-high` | Average CPU > 80%, 2×5 min | Saturated despite scaling (target is 60%)? |
| `asg-memory-high` | Memory > 85% (agent), 2×5 min | Memory pressure EC2 metrics cannot see? |
| `asg-disk-high` | Root disk > 85% (agent), 2×5 min | Disk filling before it breaks logging? |
| `asg-capacity-shortage` | Desired − in-service > 0 for 5 min | Is recovery itself failing? |

The capacity-shortage alarm is a metric-math expression
(`GroupDesiredCapacity - GroupInServiceInstances`). A single
unhealthy instance that gets replaced is normal; desired
capacity staying unmet for five minutes means launches or
health checks are failing systemically.

### Database

| Alarm | Condition | Question it answers |
|---|---|---|
| `db-cpu-high` | RDS CPU > 80%, 2×5 min | Database compute saturated? |
| `db-connections-high` | Connections > 50, 2×5 min | Connection leak or overload? |
| `db-storage-low` | Free storage < 2 GiB | Storage about to run out? |
| `db-memory-low` | Freeable memory < 50 MiB, 2×5 min | Memory pressure on a small instance? |

The freeable-memory threshold is set from the measured baseline
of `db.t3.micro`, which idles around 70–90 MiB free. An earlier
100 MiB threshold sat above the healthy baseline and alarmed on
a healthy database; thresholds must come from observed
baselines, not round numbers.

### Log-based alarms

Two metric filters convert the Flask app log into metrics:

- `ERROR` lines → `AppErrorCount` → `app-errors` alarm.
- The app's three database failure messages
  (`DB health check failed`, `Listing notes failed`,
  `Creating note failed`) → `DBFailureCount` →
  `db-connection-failures` alarm.

These identify the failing **layer** faster than edge metrics:
in Incident 004 they fired about two minutes after injection
and named the database path while the ALB still showed healthy
targets.

### Alarm hygiene

- `treat_missing_data = "notBreaching"` everywhere: a quiet
  metric is not an incident.
- Redundant alarms were deliberately removed: raw 5xx count
  (the rate alarm covers it), average latency (p95 covers it),
  and CloudFront 5xx rate (it mirrors target errors from the
  edge and mostly duplicates the same incident).

## Dashboard

One dashboard, named after the environment, organized top to
bottom by request path:

1. **ALB**: healthy/unhealthy hosts, requests and 5xx,
   response time avg/p95.
2. **ASG**: CPU, memory, disk (agent metrics).
3. **RDS**: CPU, connections, free storage, freeable memory.
4. **Application**: app errors and DB failures from logs.
5. **Capacity**: requests per healthy target, desired vs
   in-service vs pending instances.

## Cost Guardrail

When a notification email is set, an AWS Budgets monthly cost
budget (default 150 USD) alerts at 80% actual spend and 100%
forecasted spend. Monitoring the bill is part of operating the
platform, especially with NAT Gateways and Multi-AZ running.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming resources |
| `common_tags` | `map(string)` | — (required) | Common tags applied to all resources |
| `aws_region` | `string` | — (required) | Region used for dashboard widgets |
| `notification_email` | `string` | `null` | Email receiving alarms and budget alerts |
| `alb_arn_suffix` | `string` | — (required) | ALB ARN suffix (LoadBalancer dimension) |
| `target_group_arn_suffix` | `string` | — (required) | Target group ARN suffix (TargetGroup dimension) |
| `autoscaling_group_name` | `string` | — (required) | Name of the app Auto Scaling Group |
| `db_instance_id` | `string` | — (required) | RDS instance **identifier** (metric dimension) |
| `app_log_group_name` | `string` | — (required) | Log group holding the Flask app logs |
| `monthly_budget_usd` | `number` | `150` | Monthly budget; alerts at 80% actual, 100% forecasted |

Dimensions matter: ALB metrics take ARN **suffixes**, RDS
metrics take the instance **identifier**. Passing full ARNs or
internal IDs produces empty widgets and alarms that never fire,
with no error anywhere.

## Outputs

| Name | Description |
|---|---|
| `alerts_topic_arn` | ARN of the SNS alerts topic |
| `dashboard_name` | Name of the CloudWatch dashboard |

## Usage

```hcl
module "monitoring" {
  source = "../../modules/monitoring"

  name_prefix = local.name_prefix
  common_tags = local.common_tags
  aws_region  = var.aws_region

  notification_email = var.alert_email

  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  autoscaling_group_name  = module.compute.autoscaling_group_name
  db_instance_id          = module.database.db_instance_id
  app_log_group_name      = module.compute.app_log_group_name
}
```

## Design Decisions

### Detection speed vs false alarms

Evaluation windows are tuned per signal: unhealthy hosts at
1-minute periods because replacement decisions are fast, error
rates at 5 minutes with a volume floor because ratios need
samples. The tradeoff is documented by the incidents: recovery
can beat detection, which is why lifecycle notifications exist
alongside alarms instead of relying on alarms alone.

### Alarms identify layers, not just failures

Edge symptoms (5xx rate, latency), capacity signals (unhealthy
hosts, shortage), resource saturation (CPU/memory/disk), and
log-derived layer signals (app errors, DB failures) fire in
combination. Reading which subset fired localizes the fault
before opening a single log.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
