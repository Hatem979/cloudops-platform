# ALB Module

## Overview

This module creates the Application Load Balancer that sits
between CloudFront and the application instances: an
internet-facing ALB in the public subnets, an instance target
group with application-level health checks, an HTTPS listener
that only forwards requests proven to come from CloudFront, an
HTTP listener that only redirects, and the DNS record that gives
the origin its own name.

TLS terminates here. Viewers talk HTTPS to CloudFront,
CloudFront talks HTTPS to this ALB, and the ALB talks HTTP to
instances inside the private VPC — which is why the target group
shows HTTP even though the site is HTTPS end to end from the
viewer's perspective.

## What It Creates

| Resource | Purpose |
|---|---|
| `aws_lb` | Internet-facing Application Load Balancer in the public subnets |
| `aws_lb_target_group` | Instance targets on the app port, health-checked on `/api/health` |
| `aws_lb_listener` (HTTP 80) | Redirects everything to HTTPS with a 301 |
| `aws_lb_listener` (HTTPS 443) | TLS termination with the ACM certificate; forwards or 403s |
| `aws_lb_listener_rule` (optional) | Forwards only requests carrying the CloudFront secret header |
| `aws_route53_record` (optional) | `origin.<domain>` alias to the ALB, used as the CloudFront origin |

## Listeners

### HTTP (80) — redirect only

The HTTP listener never serves content. Every request gets a
301 redirect to HTTPS. In practice the ALB security group does
not even allow port 80 from the internet (see the security
module), so this listener is a safety net rather than a path
anyone uses.

### HTTPS (443) — the real entry point

- TLS policy `ELBSecurityPolicy-TLS13-1-2-2021-06`: TLS 1.2 and
  1.3 only.
- Certificate from ACM, covering the origin subdomain through
  the wildcard.
- **Default action depends on the origin secret:**
  - With `origin_header_secret` set (the deployed
    configuration), the default action is a fixed `403
    Forbidden`, and a listener rule at priority 10 forwards
    only requests carrying the `X-Origin-Verify` header with
    the secret value — the header CloudFront adds to every
    origin request.
  - Without a secret, the listener forwards everything. This
    mode exists for bootstrapping before CloudFront is wired,
    not for steady state.

Combined with the security group's CloudFront prefix list, this
means direct-to-origin access is blocked at two independent
layers: network and application.

### Invalid headers are dropped

`drop_invalid_header_fields = true` makes the ALB discard HTTP
headers with invalid characters instead of forwarding them —
a small hardening against request-smuggling style tricks.

## Target Group and Health Checks

| Setting | Value |
|---|---|
| Target type | `instance` |
| Protocol / port | HTTP on the app port (80) |
| Health check path | `/api/health` (configurable) |
| Interval / timeout | 30s / 5s |
| Healthy / unhealthy threshold | 2 / 3 consecutive checks |
| Matcher | HTTP 200 |

The health check path is the single most important setting in
this module:

- `/api/health` is served by the Flask application through
  Nginx, so a healthy target proves the **whole stack on the
  instance** works — web server, application, and proxying.
  A dead Flask process makes the instance unhealthy and the ASG
  replaces it (Incident 003).
- It deliberately does **not** check the database. If it did, an
  RDS outage would mark every instance unhealthy at once and
  the ASG would replace the fleet for a problem replacement
  cannot fix. During the database-connectivity incidents
  (004, 007) targets stayed healthy while the data layer was
  down — partial failure stayed partial.

## Origin DNS Record

When `hosted_zone_id` and `origin_domain_name` are provided, the
module creates an alias A record (`origin.<domain>`) pointing at
the ALB. CloudFront uses this name as its origin, which lets the
CloudFront-to-ALB connection use HTTPS with a certificate that
matches the hostname. `evaluate_target_health = true` lets Route
53 factor target health into its answers.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming AWS resources |
| `common_tags` | `map(string)` | `{}` | Common tags applied to AWS resources |
| `vpc_id` | `string` | — (required) | VPC the target group belongs to |
| `public_subnet_ids` | `list(string)` | — (required) | Public subnets for the ALB |
| `alb_security_group_id` | `string` | — (required) | ALB security group from the security module |
| `app_port` | `number` | `80` | Port the application listens on (validated) |
| `enable_deletion_protection` | `bool` | `false` | Deletion protection on the ALB |
| `health_check_path` | `string` | `"/api/health"` | Health check path (app health, not DB health) |
| `certificate_arn` | `string` | — (required) | ACM certificate for the HTTPS listener |
| `hosted_zone_id` | `string` | `null` | Route 53 zone for the origin record; null skips it |
| `origin_domain_name` | `string` | `null` | Domain name pointing at the ALB (CloudFront origin) |
| `origin_header_secret` | `string` (sensitive) | `null` | Secret CloudFront sends as `X-Origin-Verify`; null disables the check |

## Outputs

| Name | Description |
|---|---|
| `alb_arn` | ARN of the Application Load Balancer |
| `alb_dns_name` | DNS name of the ALB |
| `alb_zone_id` | Hosted zone ID of the ALB (for alias records) |
| `target_group_arn` | ARN of the application target group |
| `http_listener_arn` | ARN of the HTTP listener |
| `https_listener_arn` | ARN of the HTTPS listener |
| `alb_arn_suffix` | ALB ARN suffix, used as a CloudWatch metric dimension |
| `target_group_arn_suffix` | Target group ARN suffix, used as a CloudWatch metric dimension |

The two `*_arn_suffix` outputs exist for the monitoring module:
CloudWatch ALB metrics are dimensioned by ARN suffix, not by
full ARN or name.

## Usage

```hcl
module "alb" {
  source = "../../modules/alb"

  name_prefix           = local.name_prefix
  common_tags           = local.common_tags
  vpc_id                = module.networking.vpc_id
  public_subnet_ids     = values(module.networking.public_subnet_ids)
  alb_security_group_id = module.security.alb_security_group_id

  app_port          = var.app_port
  certificate_arn   = module.acm.certificate_arn
  hosted_zone_id    = module.dns.hosted_zone_id
  origin_domain_name = "origin.${var.domain_name}"

  origin_header_secret = var.origin_header_secret
}
```

## Design Decisions

### Certificate is required, not optional

An earlier version of this module treated the certificate as
optional, with conditional listeners for a no-TLS bootstrap
phase. Once the certificate existed permanently, that
conditional logic was removed: the HTTPS listener always exists,
HTTP always redirects, and the code says exactly what the
architecture does. A `moved` block preserved the existing
listener in state across the refactor, so simplifying the code
did not recreate infrastructure.

### Two layers of origin protection

The security group restricts *who can connect* (CloudFront
address ranges only); the header check restricts *what gets
forwarded* (only requests CloudFront actually sent). Either
layer alone stops casual direct access; together they also
cover a mistake in one of them.

### Deletion protection off by default

The dev environment is torn down and rebuilt regularly, so
deletion protection defaults to false and is a root-level
choice. In a production environment this would be true.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
