# ACM Module

## Overview

This module provisions a single public TLS certificate from AWS
Certificate Manager (ACM) covering a root domain and its wildcard
subdomains, and validates it automatically through Route 53 DNS
records. No manual steps, no email approval, no uploaded keys.

In this platform the one certificate serves both HTTPS
endpoints: the CloudFront distribution (`www` and apex) and the
ALB origin listener (`origin.<domain>`).

## What It Creates

| Resource | Purpose |
|---|---|
| `aws_acm_certificate` | Certificate for `<domain>` + `*.<domain>`, DNS validation |
| `aws_route53_record` (per validation option) | The CNAME records ACM requires to prove domain ownership |
| `aws_acm_certificate_validation` | Waits until ACM marks the certificate as issued |

## How Validation Works

1. ACM issues a certificate request and returns a set of
   `domain_validation_options` — one DNS record per domain name.
2. The module creates those records in the Route 53 hosted zone
   (`for_each` over the validation options, keyed by domain).
3. The validation resource blocks until ACM sees the records and
   marks the certificate `ISSUED`.
4. The module outputs the ARN **from the validation resource**,
   not from the certificate directly. Anything consuming the ARN
   therefore depends on a fully issued certificate — a listener
   or distribution can never be wired to a still-pending one.

Because the validation records stay in DNS, ACM can also
**renew the certificate automatically** before expiry, with no
human involvement.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming AWS resources |
| `common_tags` | `map(string)` | `{}` | Common tags applied to AWS resources |
| `domain_name` | `string` | — (required) | Root domain name for the certificate |
| `hosted_zone_id` | `string` | — (required) | Route 53 hosted zone used for DNS validation |

## Outputs

| Name | Description |
|---|---|
| `certificate_arn` | ARN of the validated ACM certificate |

## Usage

```hcl
module "acm" {
  source = "../../modules/acm"

  name_prefix    = local.name_prefix
  common_tags    = local.common_tags
  domain_name    = var.domain_name
  hosted_zone_id = module.dns.hosted_zone_id
}
```

## Design Decisions

### One wildcard certificate for the whole platform

The certificate covers the apex domain and `*.<domain>`, so
`www`, `origin`, and any future subdomain share one certificate,
one validation, and one renewal. Fewer moving parts, nothing to
keep in sync.

### DNS validation, fully automated

Email validation depends on a human reading a mailbox; DNS
validation is code. The records are created by Terraform, the
wait is handled by the validation resource, and renewal reuses
the same records. The whole lifecycle is unattended.

### `prevent_destroy` on the certificate

The certificate is protected from accidental destruction.
Deleting it would break HTTPS on both CloudFront and the ALB,
and re-issuing takes time. Combined with
`create_before_destroy`, replacement (if ever needed) issues the
new certificate before removing the old one, so there is never
a window without a valid certificate.

This protection is also what allows the project's safe-teardown
workflow to destroy the expensive parts of the stack while the
certificate — and the domain's HTTPS identity — survives.

### Region note

CloudFront only accepts ACM certificates from `us-east-1`. This
platform runs entirely in `us-east-1`, so the same certificate
serves both CloudFront and the regional ALB. In a multi-region
setup, this module would need a second instance pinned to
`us-east-1` for the CDN.

### Validation record details

- `ttl = 60` keeps propagation fast if records ever change.
- `allow_overwrite = true` lets Terraform adopt a record that
  already exists (for example after a state rebuild) instead of
  failing on the conflict.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
