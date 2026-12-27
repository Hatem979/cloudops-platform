# Security Test 002 — WAF Attack Simulation

| Field | Value |
|---|---|
| Date | 2026-12-27 |
| Type | Security verification (controlled attack simulation) |
| Target | CloudFront + AWS WAF in front of `www.hatem99.cv` |
| Result | **Finding, then fixed** — SQLi pattern initially passed; blocked after adding the SQLi managed rule group |
| User impact | None; normal traffic unaffected throughout |

## Objective

Verify that the WAF blocks common attack patterns at the edge,
before they reach the ALB or any instance, while normal
requests pass untouched. Four requests were sent through the
public site: one normal, three simulated attacks.

## Test Requests and Initial Results

| # | Request | Expected | Actual |
|---|---|---|---|
| 1 | `GET /` (normal) | 200 | **200** ✅ |
| 2 | SQL injection: `/api/notes?id=1 OR 1=1--` | 403 | **200** ❌ |
| 3 | XSS: `/?q=<script>alert(1)</script>` | 403 | **403** ✅ |
| 4 | Path traversal: `/../../etc/passwd` | 403/400 | **400** ✅ |

![Normal request passes, SQLi passes](screenshots/01-normal-request-and-sqli-passed.png)
*01 — Normal request returns 200. So does the SQL injection
simulation: the finding.*

![XSS blocked, traversal rejected](screenshots/02-xss-blocked-traversal-rejected.png)
*02 — XSS is blocked by WAF (403 from CloudFront); the
traversal path is rejected as malformed (400).*

## Finding: SQL Injection Pattern Passed the WAF

The web ACL carried `AWSManagedRulesCommonRuleSet`, the IP
reputation list, and a rate limit. The Common Rule Set covers
XSS and generic bad inputs, but SQL injection detection lives
in a separate managed group,
`AWSManagedRulesSQLiRuleSet`, which was not attached.

Actual risk was low, for two independent reasons:

- The `/api/notes` endpoint ignores the `id` parameter.
- All application queries are parameterized, so injected text
  can never become SQL.

But defense in depth means the edge should reject the pattern
on sight rather than relying on the application layer alone.

## Fix

Two managed rule groups were added to the web ACL in the CDN
module, with priorities renumbered:

| Priority | Rule group |
|---|---|
| 10 | `AWSManagedRulesCommonRuleSet` (existing) |
| 20 | `AWSManagedRulesSQLiRuleSet` (**added**) |
| 30 | `AWSManagedRulesKnownBadInputsRuleSet` (**added**) |
| 40 | `AWSManagedRulesAmazonIpReputationList` (existing) |
| 50 | Rate limit 2000 req / 5 min / IP (existing) |

Known Bad Inputs was added at the same time: it blocks known
exploit payloads (for example Log4j-style patterns) and costs
about the same as any other managed group.

## Verification After Fix

The identical SQL injection request was re-sent after apply:

```bash
curl -I "https://www.hatem99.cv/api/notes?id=1%20OR%201=1--"
# HTTP/2 403  (server: CloudFront)
```

A normal request immediately after still returned 200,
proving the new rules block attack patterns without breaking
legitimate traffic.

![SQLi blocked after fix, normal traffic fine](screenshots/03-sqli-blocked-after-fix.png)
*03 — Same injection request now blocked at the edge; normal
request still 200.*

## Timeline (EET, UTC+2)

| Time | Event |
|---|---|
| 10:19 | Normal request 200; SQLi simulation **200 (finding)** |
| 10:19 | XSS blocked 403; path traversal rejected 400 |
| ~10:25 | Root cause identified: SQLi managed group not attached |
| ~10:35 | CDN module updated; Terraform apply |
| 10:41 | SQLi re-test blocked 403; normal request still 200 |

## Lessons

- "WAF is on" is not a security posture. Which managed groups
  are attached decides what is actually blocked, and the only
  way to know is to send the patterns and watch.
- A passing attack simulation is a successful test. It found
  a real gap cheaply, in a controlled way, before anyone else
  did.
- Layered defense worked as designed even during the gap:
  parameterized queries meant the pattern that passed the edge
  still could not become an injection.

## Evidence Index

| # | Screenshot | Proves |
|---|---|---|
| 01 | `01-normal-request-and-sqli-passed.png` | Baseline 200; SQLi finding (200) |
| 02 | `02-xss-blocked-traversal-rejected.png` | XSS blocked 403; traversal rejected 400 |
| 03 | `03-sqli-blocked-after-fix.png` | SQLi blocked after fix; normal traffic unaffected |
