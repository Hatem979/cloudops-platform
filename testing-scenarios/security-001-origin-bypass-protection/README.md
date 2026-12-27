# Security Test 001 — Origin Bypass Protection

| Field | Value |
|---|---|
| Date | 2026-12-27 |
| Type | Security verification (controlled attack simulation) |
| Target | ALB origin (`origin.hatem99.cv`) behind CloudFront |
| Result | **Pass** — both protection layers held |
| User impact | None; the site stayed up throughout |

## Objective

Prove that the Application Load Balancer cannot be reached
except through CloudFront, even by an attacker who knows the
origin hostname. Bypassing the CDN would skip the WAF, the
rate limit, and every edge protection, so the origin must
defend itself with two independent layers:

1. **Network layer** — the ALB security group accepts HTTPS
   only from the AWS-managed CloudFront origin-facing prefix
   list (`com.amazonaws.global.cloudfront.origin-facing`).
2. **Application layer** — CloudFront injects a secret
   `X-Origin-Verify` header on every origin request. The ALB
   listener forwards only requests carrying the exact secret;
   everything else gets a fixed `403 Forbidden`.

Either layer alone would stop a casual bypass. Together they
mean an attacker must both originate from CloudFront's address
ranges *and* know a secret that never leaves AWS configuration.

## Baseline

The site served normally through CloudFront, database
connected at 15.7 ms, notes working.

![Site healthy via CloudFront](screenshots/01-site-healthy-via-cloudfront.png)
*01 — Baseline: the normal path works.*

## Test 1 — Direct origin access (network layer)

```bash
curl -I https://origin.hatem99.cv
```

Result: connection timed out after ~134 seconds with no
response at all.

![Direct origin connection timeout](screenshots/02-direct-origin-connection-timeout.png)
*02 — Direct access is silently dropped by the security group.*

The silence is the point: security groups drop unauthorized
packets without replying, so the attacker cannot even confirm
a service exists behind the hostname.

## Test 2 — Missing and wrong secret header (application layer)

A direct request cannot reach the ALB to test the header, so
the test was made controlled: a temporary security-group rule
allowed HTTPS from the tester's single public IP (`/32`) only,
the header checks ran, and the rule was removed immediately
after.

```bash
curl -I https://origin.hatem99.cv
curl -I -H "X-Origin-Verify: wrong-secret" https://origin.hatem99.cv
```

Result: both returned `HTTP/2 403` from the ALB itself
(`server: awselb/2.0`). The requests passed the network layer
and were still rejected, because neither carried the correct
secret.

![Missing and wrong header rejected](screenshots/03-missing-and-wrong-header-403.png)
*03 — No header and wrong header both get 403 from the ALB.*

## Cleanup verification

The temporary rule was deleted and direct access was
re-tested: blocked again, this time with a 10-second connect
timeout to avoid the long wait.

![Direct access blocked again](screenshots/04-direct-access-blocked-again.png)
*04 — After cleanup, direct access times out again.*

The ALB security group was inspected to confirm exactly one
inbound rule remains: HTTPS from the CloudFront prefix list.

![ALB security group](screenshots/05-alb-security-group-prefix-list-only.png)
*05 — One inbound rule: HTTPS from the CloudFront prefix list.*

## Timeline (EET, UTC+2)

| Time | Event |
|---|---|
| 10:05 | Baseline confirmed: site healthy via CloudFront |
| 10:08 | Direct origin request timed out (~134 s, no response) |
| ~10:12 | Temporary `/32` allow rule added for header test |
| 10:13 | Missing header → 403; wrong header → 403 |
| 10:15 | Temporary rule removed; direct access blocked again |
| 10:16 | Security group verified: prefix-list rule only |

## Conclusion

Both layers held independently:

- **Network**: an outside address gets silence, not a service.
- **Application**: even with network access granted, requests
  without the exact secret header are rejected by the ALB
  before reaching any instance.

The only working path to the application is
Route 53 → CloudFront (with WAF) → ALB → instances, which is
the path the architecture intends.

## Lessons

- A public ALB behind CloudFront is only as private as its
  security group and listener rules. The origin hostname is
  not a secret and must not be treated as one.
- Testing the second layer required temporarily weakening the
  first — done with a single-IP rule, a short window, and
  explicit cleanup verification, the same discipline as any
  controlled fault injection.
- The header secret lives in `terraform.tfvars` (never
  committed) and in the CloudFront/ALB configuration. Rotating
  it is a one-variable change plus apply.

## Evidence Index

| # | Screenshot | Proves |
|---|---|---|
| 01 | `01-site-healthy-via-cloudfront.png` | Baseline: normal path works |
| 02 | `02-direct-origin-connection-timeout.png` | Network layer drops direct access |
| 03 | `03-missing-and-wrong-header-403.png` | Application layer rejects bad/missing secret |
| 04 | `04-direct-access-blocked-again.png` | Cleanup restored the block |
| 05 | `05-alb-security-group-prefix-list-only.png` | Only the prefix-list rule remains |
