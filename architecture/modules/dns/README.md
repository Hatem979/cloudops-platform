# DNS Module

## Overview

This module creates the Route 53 public hosted zone for the
platform's domain. It is intentionally tiny — one resource —
because its job is to be the stable foundation everything else
points at: the ACM validation records, the CloudFront alias
records, and the ALB origin record all live in this zone, and
the zone itself must outlive every teardown of the stack behind
it.

## What It Creates

| Resource | Purpose |
|---|---|
| `aws_route53_zone` | Public hosted zone for the root domain |

Records are **not** created here. Each module creates the
records it owns — ACM creates its validation records, the CDN
module creates the site aliases, the ALB module creates the
origin record — all receiving `hosted_zone_id` from this
module's output. Ownership stays with the resource the record
points at, so records are created and destroyed with their
targets.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `name_prefix` | `string` | — (required) | Prefix used for naming AWS resources |
| `common_tags` | `map(string)` | `{}` | Common tags applied to AWS resources |
| `domain_name` | `string` | — (required) | Root domain name for the hosted zone |

## Outputs

| Name | Description |
|---|---|
| `hosted_zone_id` | ID of the Route 53 hosted zone |
| `name_servers` | Name servers to set at the domain registrar |

## Usage

```hcl
module "dns" {
  source = "../../modules/dns"

  name_prefix = local.name_prefix
  common_tags = local.common_tags
  domain_name = var.domain_name
}
```

## One-Time Setup: Registrar Delegation

Creating the zone is not enough — the domain registrar must
delegate to it. After the first apply:

1. Read the `name_servers` output (four Route 53 name servers).
2. Set them as the domain's name servers at the registrar.
3. Wait for propagation. Delegation changes can take hours to
   be visible everywhere, which is why this module is applied
   first and the rest of the edge stack (ACM validation,
   CloudFront aliases) only after propagation completes.

This is the one manual step in the platform's DNS, and it
happens once. Everything after it is code.

## Design Decisions

### `prevent_destroy` on the zone

The hosted zone is protected from destruction, and this is the
most important line in the module. If the zone were deleted and
recreated, Route 53 would assign **different name servers**,
the registrar delegation would point at a dead zone, and the
domain would stop resolving until someone updated the registrar
and waited for propagation again — hours of downtime from one
careless destroy.

The protection is also what makes the project's safe-teardown
workflow work: the expensive resources are destroyed overnight
while the zone, the certificate, and the domain's identity
survive, so startup needs no DNS changes at all.

### Records belong to their owners

This module could centralize every DNS record, but it does not.
A record's lifecycle matches its target's lifecycle: when the
CDN is torn down, its alias records go with it; when it returns,
they return. Centralizing records here would create ordering
problems and a module that changes for every other module's
reasons.

## Requirements

| Name | Version |
|---|---|
| Terraform | `>= 1.10.0` |
| AWS provider | `~> 6.0` |
