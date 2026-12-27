# Incident 005 — RDS Multi-AZ Failover

| Field | Value |
|---|---|
| Date | 2026-12-26 |
| Type | Deliberate fault injection (forced failover, run twice) |
| Environment | dev (`us-east-1`) |
| Severity | Low — seconds of database unavailability |
| Status | Resolved automatically by RDS |

## Summary

A forced Multi-AZ failover was triggered on the RDS MySQL
instance. The standby in the other Availability Zone was promoted
to primary, the endpoint DNS flipped to it, and the application
recovered on its own with no configuration change and no data
loss. User-visible database unavailability was about 11 seconds.
The failover was run a second time, which flipped the primary
back to the original AZ.

## Objective

- Prove synchronous replication protects committed data (RPO = 0).
- Measure real failover time from the application's point of view.
- Prove the application needs no change: same endpoint, new primary.

## How Multi-AZ replication works here

Replication is fully managed by RDS. A write is acknowledged only
after it is committed on both the primary and the synchronous
standby in the other AZ. The standby has no endpoint and serves no
reads; it exists only to be promoted. On failover, RDS promotes
the standby and updates the DNS record behind the same endpoint,
so clients reconnect to the new primary automatically. Existing
connections are dropped.

## Preconditions

- `MultiAZ = True`, primary in `us-east-1a`, status `available`.
- Marker note created ("Incident 005 — RDS Multi-AZ Failover").
- Monitoring loop requesting `/api/health/db` every 5 seconds.

![Website before failover](screenshots/01-before-website-marker-note.png)
*Before injection: database connected, marker note present.*

![Primary AZ before failover](screenshots/02-before-primary-az-us-east-1a.png)
*Before injection: primary in `us-east-1a`, Multi-AZ enabled.*

## Fault Injection

```bash
aws rds reboot-db-instance --region us-east-1 \
  --db-instance-identifier cloudops-platform-dev-mysql \
  --force-failover
```

## Timeline (Africa/Cairo, UTC+2)

| Time | Event |
|---|---|
| 16:20:51 | Marker note created |
| 16:23:49 | First failover started (RDS event) |
| 16:23:52 | Monitoring loop: first `503` |
| 16:23:58 | Monitoring loop: second `503` |
| 16:24:03 | Monitoring loop back to `200` |
| 16:24:23 | First failover completed (RDS event); primary now in `us-east-1b` |
| 16:28:04 | Second failover started |
| 16:28:53 | Second failover completed; primary back in `us-east-1a` |

![Monitoring loop during failover](screenshots/03-during-monitoring-loop-503.png)
*Only two failed requests (~11 seconds) during the failover.*

![RDS rebooting during failover](screenshots/04-during-rds-rebooting.png)
*Console during failover: status `Rebooting`.*

![RDS available after failover](screenshots/05-after-rds-available.png)
*After failover: status `Available`, primary back in `us-east-1a`
after the second run.*

![RDS events](screenshots/06-after-rds-events-failover-completed.png)
*RDS event log: two complete failovers, each started and
completed, both user-requested.*

## Why the primary AZ looked unchanged

After the exercise the primary was again in `us-east-1a`, which
initially suggested no failover had happened. The RDS event log
showed the truth: the failover ran **twice** — 16:23:49→16:24:23
(1a → 1b) and 16:28:04→16:28:53 (1b → 1a) — so the primary ended
where it started. Lesson: verify with events, not assumptions.

## Impact

- Database unavailable to the app for ~11 seconds per failover
  (2 failed health requests); website itself stayed up.
- No alarms fired: the interruption was far below alarm
  evaluation windows.
- No data loss; marker note and all previous notes intact.

## RTO / RPO

| Metric | Result |
|---|---|
| User-visible RTO | ~11 seconds (first 503 → first 200) |
| RDS failover duration | 34 seconds (started → completed event) |
| RPO | 0 — synchronous replication; no committed data lost |

## Lessons Learned

1. **Multi-AZ failover is fast and boring — by design.**
   Endpoint unchanged, app unchanged, seconds of impact.
2. **Application behavior matters more than failover speed.**
   Short connect timeouts and retry-on-new-connection behavior
   decide how much of the failover users feel. This app opens a
   fresh connection per request, so recovery was immediate once
   DNS flipped.
3. **Verify with the event log.** The unchanged AZ was a red
   herring caused by running the failover twice; RDS events gave
   the authoritative timeline.
4. **Multi-AZ is availability, not backup.** It protects against
   AZ/instance failure with RPO 0, but not against deletion or
   corruption — that is what automated backups (7-day retention
   here) are for.

## Evidence Index

| # | Screenshot | What it proves |
|---|---|---|
| 01 | [`01-before-website-marker-note.png`](screenshots/01-before-website-marker-note.png) | Healthy baseline, marker note |
| 02 | [`02-before-primary-az-us-east-1a.png`](screenshots/02-before-primary-az-us-east-1a.png) | Primary AZ and Multi-AZ status before |
| 03 | [`03-during-monitoring-loop-503.png`](screenshots/03-during-monitoring-loop-503.png) | ~11s user-visible interruption |
| 04 | [`04-during-rds-rebooting.png`](screenshots/04-during-rds-rebooting.png) | RDS rebooting during failover |
| 05 | [`05-after-rds-available.png`](screenshots/05-after-rds-available.png) | RDS available after failover |
| 06 | [`06-after-rds-events-failover-completed.png`](screenshots/06-after-rds-events-failover-completed.png) | Two completed failovers in event log |
