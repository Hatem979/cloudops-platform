# Incident 004 — Database Connectivity Loss

| Field | Value |
|---|---|
| Date | 2026-12-26 |
| Type | Deliberate fault injection (simulated human error) |
| Environment | dev (`us-east-1`) |
| Severity | Medium — data layer unavailable, site itself up |
| Status | Resolved via Terraform (drift correction) |

## Summary

The security-group rule allowing the app tier to reach RDS MySQL
on port 3306 was manually revoked, simulating a common network
misconfiguration. The website stayed up and both instances stayed
healthy, but every database-backed request failed with a
connection timeout. Six alarms fired across the app, database,
ALB, and CloudFront layers. Recovery was a single
`terraform apply`, which detected the drift and recreated exactly
the deleted rule.

## Objective

- Prove layer separation: a database outage must not take the
  whole site or the instances down with it.
- Prove the monitoring stack identifies the failing layer
  (DB connection failures) rather than only reporting symptoms.
- Prove infrastructure drift is detected and corrected from code.

## Preconditions

- 2 healthy targets; marker note created
  ("Incident 004 — Database Connectivity Loss", 15:48).
- SNS subscription confirmed.

![Website before injection](screenshots/01-before-website-marker-note.png)
*Before injection: database connected, marker note present.*

## Fault Injection

```bash
aws ec2 revoke-security-group-ingress --region us-east-1 \
  --group-id <database-sg-id> \
  --protocol tcp --port 3306 \
  --source-group <app-sg-id>
```

![Revoking the database SG rule](screenshots/02-injection-revoke-sg-rule.png)
*Injection: the `database_from_app` ingress rule is revoked.*

Traffic was generated against `/api/health/db` every 5 seconds
to exercise the failure path.

## Timeline (Africa/Cairo, UTC+2)

| Time | Event |
|---|---|
| 15:48 | Marker note created |
| 15:52 | SG rule revoked — app tier can no longer reach RDS |
| 15:53 | Website shows MySQL connection timeout; notes unavailable; targets still 2 healthy |
| 15:54:38 | `app-errors` alarm fires (9 errors in 5 min) |
| 15:54:51 | `db-connection-failures` alarm fires (9 failures in 5 min) |
| ~15:57 | `target-5xx` alarm in ALARM state |
| 16:00:40 | `latency-p95-high` alarm fires (p95 ≈ 5.0s — the DB connect timeout) |
| 16:02:19 | `cloudfront-5xx` alarm fires (5xx error rate up to ~94%) |
| 16:06 | `terraform plan`: 1 to add (the deleted SG rule), 0 to change, 0 to destroy |
| ~16:06 | `terraform apply` recreates the rule |
| 16:07 | Website verified: database connected (23.9 ms), marker note present |
| 16:10:38 | `app-errors` alarm back to OK |
| 16:10:51 | `db-connection-failures` alarm back to OK |

![Website during the fault](screenshots/03-during-website-db-disconnected.png)
*During the fault: page loads, database shows connection timeout,
notes unavailable.*

![Targets still healthy](screenshots/04-during-targets-still-healthy.png)
*Key evidence: both targets remain healthy — the health check
(`/api/health`) correctly does not depend on the database.*

![DB failures alarm](screenshots/05-during-db-failures-alarm.png)
*Detection at the right layer: `db-connection-failures` in ALARM.*

![DB failures alarm email](screenshots/06-during-db-failures-alarm-email.png)
*SNS email for the DB connection failures alarm.*

![App errors alarm email](screenshots/07-during-app-errors-alarm-email.png)
*SNS email for the app errors alarm.*

![Target 5xx alarm](screenshots/08-during-target-5xx-alarm.png)
*Symptom layer: ALB target 5xx alarm.*

![Dashboard during the fault](screenshots/09-during-dashboard-db-failures.png)
*Dashboard: DB failure and app error counts climbing; RDS itself
idle (CPU ~4%, zero connections) — the database was healthy,
just unreachable.*

![Latency alarm email](screenshots/10-during-latency-p95-alarm-email.png)
*Latency p95 ≈ 5s, matching the app's DB connect timeout.*

![Monitoring loop returning 503](screenshots/11-during-monitoring-loop-503.png)
*Every `/api/health/db` request returns 503 during the fault.*

## Resolution

```bash
terraform plan    # 1 to add, 0 to change, 0 to destroy
terraform apply
```

![Terraform plan showing drift](screenshots/12-recovery-terraform-plan-drift.png)
*Drift detection: Terraform plans to recreate exactly the
manually deleted rule and nothing else.*

![Website after recovery](screenshots/13-after-website-db-connected.png)
*After recovery: database connected, all notes intact.*

![DB alarm OK email](screenshots/14-recovery-db-alarm-ok-email.png)
*Recovery notification for the DB failures alarm.*

![DB alarm back to OK](screenshots/15-after-db-alarm-back-to-ok.png)
*Alarm history: OK → ALARM → OK.*

![Dashboard after recovery](screenshots/16-after-dashboard-recovery.png)
*Dashboard: failure counts returning to zero.*

## Impact

- Database-backed functionality (notes, DB health) unavailable
  for ~14 minutes; static site and instance layer unaffected.
- No instance was replaced — correctly, since instances were
  healthy. Replacing them would not have helped.
- No data loss.

## Detection

Six alarms fired, from root-cause layer to edge symptom:
`db-connection-failures` and `app-errors` (log-based, ~2 min),
`target-5xx`, `slow-response`, `latency-p95-high`, and
`cloudfront-5xx`. The log-based DB failure alarm pointed
directly at the failing layer; RDS metrics staying flat
(zero connections, low CPU) confirmed the database itself was
fine and the fault was in connectivity.

## RTO / RPO

| Metric | Result |
|---|---|
| Detection time | ~2 minutes to first alarm email |
| Service RTO | ~14 minutes of partial outage (data layer only), ending immediately on `terraform apply` |
| Recovery action time | Under 1 minute once the fix was applied |
| RPO | 0 — no data loss |

## Lessons Learned

1. **Health checks must not depend on downstream services.**
   `/api/health` kept healthy instances in service; a
   DB-dependent check would have triggered pointless instance
   replacement during a database-side fault.
2. **Log-based alarms identify the layer.** DB failure logs
   named the problem; edge alarms (CloudFront 5xx) only showed
   symptoms. Both are useful, for different questions.
3. **Timeouts become latency.** The 5-second DB connect timeout
   appeared verbatim as p95 latency. Fail-fast timeouts and
   circuit breaking would bound user-visible latency in a real
   outage.
4. **Drift correction is the recovery procedure.** Manual change
   → `terraform plan` shows exactly one resource to recreate →
   apply. No console archaeology, no guesswork.

## Evidence Index

| # | Screenshot | What it proves |
|---|---|---|
| 01 | [`01-before-website-marker-note.png`](screenshots/01-before-website-marker-note.png) | Healthy baseline, marker note |
| 02 | [`02-injection-revoke-sg-rule.png`](screenshots/02-injection-revoke-sg-rule.png) | Fault injection command |
| 03 | [`03-during-website-db-disconnected.png`](screenshots/03-during-website-db-disconnected.png) | Site up, database unreachable |
| 04 | [`04-during-targets-still-healthy.png`](screenshots/04-during-targets-still-healthy.png) | Instances correctly stay healthy |
| 05 | [`05-during-db-failures-alarm.png`](screenshots/05-during-db-failures-alarm.png) | Root-cause-layer alarm |
| 06 | [`06-during-db-failures-alarm-email.png`](screenshots/06-during-db-failures-alarm-email.png) | Alarm email delivered |
| 07 | [`07-during-app-errors-alarm-email.png`](screenshots/07-during-app-errors-alarm-email.png) | App errors alarm email |
| 08 | [`08-during-target-5xx-alarm.png`](screenshots/08-during-target-5xx-alarm.png) | ALB symptom alarm |
| 09 | [`09-during-dashboard-db-failures.png`](screenshots/09-during-dashboard-db-failures.png) | RDS idle while app fails |
| 10 | [`10-during-latency-p95-alarm-email.png`](screenshots/10-during-latency-p95-alarm-email.png) | Timeout visible as latency |
| 11 | [`11-during-monitoring-loop-503.png`](screenshots/11-during-monitoring-loop-503.png) | Continuous 503 responses |
| 12 | [`12-recovery-terraform-plan-drift.png`](screenshots/12-recovery-terraform-plan-drift.png) | Drift detected by Terraform |
| 13 | [`13-after-website-db-connected.png`](screenshots/13-after-website-db-connected.png) | Recovery verified, data intact |
| 14 | [`14-recovery-db-alarm-ok-email.png`](screenshots/14-recovery-db-alarm-ok-email.png) | Recovery email delivered |
| 15 | [`15-after-db-alarm-back-to-ok.png`](screenshots/15-after-db-alarm-back-to-ok.png) | Alarm returned to OK |
| 16 | [`16-after-dashboard-recovery.png`](screenshots/16-after-dashboard-recovery.png) | Failure counts back to zero |
