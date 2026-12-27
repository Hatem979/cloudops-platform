# CDN Module

## Overview

This module puts a CloudFront distribution in front of the ALB
origin, terminates viewer HTTPS at the edge, optionally attaches
a WAF web ACL, and creates the Route 53 alias records that point
the site's domain names at the distribution.

CloudFront here is primarily a **security and delivery edge**,
not a cache: the application is dynamic, so caching is disabled
and every request reaches the origin. What the edge provides is
TLS termination, HTTP/2 and HTTP/3, IPv6, WAF filtering, and a
single public entry point that lets the origin refuse everyone
else.

## Request Flow

```text
Viewer --HTTPS--> CloudFront (+ WAF) --HTTPS + X-Origin-Verify--> ALB
   ^                                                                |
   |                                                                v
Route 53 alias A/AAAA                                        App instances
```

## What It Creates

| Resource | Purpose |
|---|---|
| `aws_cloudfront_distribution` | The distribution: HTTPS-only origin, redirect-to-https for viewers, HTTP/2+3, IPv6 |
| `aws_route53_record` A + AAAA per alias | Points each domain name at the distribution |
| `aws_wafv2_web_acl` (optional) | Managed rule sets + per-IP rate limiting |
| Data sources for 3 managed policies | Cache, origin request, and response headers policies looked up by name |

## Distribution Behavior

| Setting | Value | Why |
|---|---|---|
| Viewer protocol | `redirect-to-https` | Plain HTTP never serves content |
| Origin protocol | `https-only`, TLS 1.2 | CloudFront-to-ALB traffic is encrypted |
| Cache policy | `Managed-CachingDisabled` | Dynamic app; stale responses would hide instance and database state |
| Origin request policy | `Managed-AllViewer` | Forward all headers/query strings to the origin |
| Response headers | `Managed-SecurityHeadersPolicy` | HSTS, X-Content-Type-Options, frame protection, etc. |
| Compression | On | Smaller responses for text content |
| HTTP versions | HTTP/2 and HTTP/3 | Modern protocol support at the edge |
| IPv6 | Enabled, with AAAA alias records | IPv6-only clients can reach the site |
| Price class | `PriceClass_100` (default) | Cheapest edge locations; enough for this audience |
| Minimum TLS | `TLSv1.2_2021`, SNI-only | No legacy TLS at the edge |

Managed policies are **looked up by name through data sources**,
never hardcoded by ID. A mistyped policy ID passes
`terraform validate` and fails at apply; a name lookup fails
fast and reads clearly.

## Origin Protection

The origin ALB accepts traffic from CloudFront only, enforced at
two independent layers:

1. **Network layer** (security module): the ALB security group
   allows HTTPS only from the CloudFront managed prefix list.
2. **Application layer** (this module + ALB module): when
   `origin_header_secret` is set, CloudFront adds a secret
   `X-Origin-Verify` header to every origin request, and the ALB
   listener forwards only requests carrying it, returning 403
   otherwise.

Either layer alone blocks direct-to-origin access; together they
also cover mistakes in one of them. The secret is a sensitive
variable supplied through `terraform.tfvars`, never committed.

## WAF

When `enable_waf` is true (default), a `CLOUDFRONT`-scope web
ACL is attached with default action **allow** and five rules:

| Priority | Rule | Purpose |
|---|---|---|
| 10 | `AWSManagedRulesCommonRuleSet` | Common exploits: XSS, path traversal, size limits, bad inputs |
| 20 | `AWSManagedRulesSQLiRuleSet` | SQL injection patterns in query strings, headers, and body |
| 30 | `AWSManagedRulesKnownBadInputsRuleSet` | Known exploit inputs (e.g. Log4j-style payloads) |
| 40 | `AWSManagedRulesAmazonIpReputationList` | Blocks IPs Amazon identifies as malicious |
| 50 | Rate limit: 2000 requests / 5 min / IP | Blunts scraping and simple flooding |

The SQLi and Known Bad Inputs groups were added after Security
Test 002 showed a simulated SQL injection request passing the
Common Rule Set with HTTP 200; see
`security-tests/security-002-waf-attack-simulation/`.

All rules emit CloudWatch metrics and sampled requests, so WAF
decisions are observable rather than silent.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming AWS resources |
| `common_tags` | `map(string)` | `{}` | Common tags applied to AWS resources |
| `aliases` | `list(string)` | — (required) | Domain names served by the distribution |
| `origin_domain_name` | `string` | — (required) | Domain name of the ALB origin |
| `certificate_arn` | `string` | — (required) | ACM certificate ARN (must be in `us-east-1`) |
| `hosted_zone_id` | `string` | — (required) | Route 53 hosted zone for the alias records |
| `price_class` | `string` | `"PriceClass_100"` | CloudFront price class (validated) |
| `origin_header_secret` | `string` (sensitive) | `null` | Secret sent as `X-Origin-Verify`; null disables the header |
| `enable_waf` | `bool` | `true` | Attach the WAF web ACL |

## Outputs

| Name | Description |
|---|---|
| `distribution_id` | ID of the CloudFront distribution |
| `distribution_domain_name` | Domain name of the CloudFront distribution |
| `distribution_arn` | ARN of the CloudFront distribution |

## Usage

```hcl
module "cdn" {
  source = "../../modules/cdn"

  name_prefix        = local.name_prefix
  common_tags        = local.common_tags
  aliases            = ["www.${var.domain_name}", var.domain_name]
  origin_domain_name = "origin.${var.domain_name}"
  certificate_arn    = module.acm.certificate_arn
  hosted_zone_id     = module.dns.hosted_zone_id

  origin_header_secret = var.origin_header_secret
  enable_waf           = true
}
```

## Design Decisions

### Caching disabled, on purpose

The application serves live instance and database state; caching
would serve stale health information and mask exactly the
behavior this platform exists to observe. Static-asset caching
can be added later with a second cache behavior without touching
the dynamic path.

### A and AAAA alias records together

The distribution has IPv6 enabled, so every alias gets both an
A (IPv4) and an AAAA (IPv6) alias record. IPv6-only clients —
common on mobile networks — can reach the site, and alias
records follow the distribution automatically with no query
charges.

### WAF default-allow with managed rules

The ACL allows by default and blocks what managed rules and the
rate limit catch. For a public site this is the right posture:
known-bad traffic is filtered at the edge before it costs origin
capacity, and legitimate traffic is never blocked by an
over-broad allowlist.

### Certificate from `us-east-1`

CloudFront accepts ACM certificates only from `us-east-1`. The
platform runs in that region, so one certificate serves both the
distribution and the ALB origin listener.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
